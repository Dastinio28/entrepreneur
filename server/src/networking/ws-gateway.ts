/**
 * WebSocket gateway, protocol v1 (docs/MULTIPLAYER.md): `/v1/ws`.
 *
 * Flow: the client logs in over HTTP (`POST /login`), opens the socket and sends `hello` with the
 * session token. The server answers `welcome` then a full `season_snapshot`, pushes a full
 * `tick_update` after every simulated day and a light one (clock, founder, social) every game hour,
 * and answers each `command` with exactly one `command_result` (idempotent on `commandId`). The world
 * layer (presence, chat, emotes, block/mute, location gates) lives in world/world-gateway.ts. Frames
 * are JSON text, validated with the zod schemas of `shared/schemas/protocol`; limits, heartbeats and
 * "newest connection wins" follow the document.
 */
import type { IncomingMessage, Server } from 'node:http';
import type { Duplex } from 'node:stream';
import { WebSocketServer } from 'ws';
import type { RawData, WebSocket } from 'ws';
import { COMMAND_TYPES } from '../../../shared/constants/command-types.ts';
import { SEGMENT_IDS } from '../../../shared/constants/catalog-ids.ts';
import { decodeClientFrame, PROTOCOL_LIMITS, PROTOCOL_VERSION } from '../../../shared/schemas/protocol/messages.ts';
import type { ClientMessage, ProtocolErrorCode } from '../../../shared/schemas/protocol/messages.ts';
import { latestNotificationSeq, notificationSeq, notificationsAfter } from '../simulation/season/notifications.ts';
import { resolveMentions } from '../simulation/season/social-state.ts';
import { wireResult } from './command-result.ts';
import { TokenBucket } from './rate-limit.ts';
import type { SeasonRuntime } from './season-runtime.ts';
import type { Sessions } from './sessions.ts';
import { buildView } from './view.ts';
import { founderView, mentionName, socialView } from './view-world.ts';
import { clockPayload } from './world/clock.ts';
import { WorldGateway } from './world/world-gateway.ts';

export const WS_PATH = '/v1/ws';
export const SERVER_VERSION = '0.1.0';

/** WebSocket close codes used by the gateway (4000-4999 are application codes). */
export const CLOSE = {
  normal: 1000,
  restarting: 1012,
  policy: 1008,
  tooLarge: 1009,
  badData: 1003,
  notAuthenticated: 4401,
  silent: 4408,
  replaced: 4409,
  seasonRolled: 4410,
} as const;

export interface GatewayClock {
  /** Real milliseconds per game day (0 = manual clock). */
  readonly msPerDay: number;
  /** Epoch ms at which game day 0 of the current season began. */
  readonly startedAtMs: number;
}

interface Connection {
  readonly ws: WebSocket;
  readonly bucket: TokenBucket;
  outSeq: number;
  inSeq: number;
  participantId: string | undefined;
  /** The bearer token of the hello, kept to close the socket when that token is revoked (logout). */
  token: string | undefined;
  lastActivityMs: number;
  abuse: number;
  /** Highest notification sequence already sent to this connection (in a snapshot or as a push). */
  notifSeq: number;
  helloTimer: NodeJS.Timeout | undefined;
}

export interface GatewayOptions {
  readonly runtime: () => SeasonRuntime;
  readonly sessions: Sessions;
  readonly clock: () => GatewayClock;
  readonly now?: () => number;
  /** Overrides of the protocol timing, for tests (defaults: PROTOCOL_LIMITS). */
  readonly timing?: { readonly helloTimeoutMs?: number; readonly silenceTimeoutMs?: number; readonly sweepIntervalMs?: number };
  /** Location gates for human seats (default false; `npm run server` turns them on). */
  readonly worldGates?: boolean;
  /** Presence broadcast period in ms (0 = on demand only). */
  readonly presenceBroadcastMs?: number;
}

/** Calendar of the 30-day game month, 12 months a year; `hour` is the game hour (0-23). */
export function gameDate(day: number, hour = 0): { year: number; month: number; day: number; hour: number } {
  return { year: Math.floor(day / 360) + 1, month: Math.floor((day % 360) / 30) + 1, day: (day % 30) + 1, hour };
}

export class WsGateway {
  private readonly options: GatewayOptions;
  private readonly now: () => number;
  private readonly wss = new WebSocketServer({ noServer: true, maxPayload: PROTOCOL_LIMITS.maxServerFrameBytes, perMessageDeflate: false });
  private readonly connections = new Set<Connection>();
  private readonly commandBuckets = new Map<string, TokenBucket>();
  private heartbeat: NodeJS.Timeout | undefined;
  readonly world: WorldGateway;

  constructor(options: GatewayOptions) {
    this.options = options;
    this.now = options.now ?? Date.now;
    this.world = new WorldGateway({
      runtime: options.runtime,
      clock: options.clock,
      now: this.now,
      worldGates: options.worldGates ?? false,
      broadcastMs: options.presenceBroadcastMs ?? 0,
      outlet: {
        send: (pid, type, payload) => {
          for (const c of this.connections) if (c.participantId === pid) this.send(c, type, payload);
        },
        error: (pid, code, message, refSeq) => {
          for (const c of this.connections) if (c.participantId === pid) this.sendError(c, code, message, refSeq);
        },
        onlineIds: () => [...new Set([...this.connections].map((c) => c.participantId).filter((id): id is string => id !== undefined))],
        refresh: (pid) => {
          for (const c of this.connections) if (c.participantId === pid) this.sendUpdate(c);
        },
      },
    });
  }

  /** Routes HTTP upgrade requests for `/v1/ws` to this gateway. */
  attach(http: Server): void {
    http.on('upgrade', (req: IncomingMessage, socket: Duplex, head: Buffer) => {
      const path = new URL(req.url ?? '/', 'http://localhost').pathname;
      if (path !== WS_PATH) {
        socket.destroy();
        return;
      }
      this.wss.handleUpgrade(req, socket, head, (ws) => this.accept(ws));
    });
    this.heartbeat = setInterval(() => this.sweepSilent(), this.options.timing?.sweepIntervalMs ?? 5_000);
    this.heartbeat.unref();
    this.world.start();
  }

  /** Closes the sockets that authenticated with a token that was just revoked. */
  disconnectToken(token: string): void {
    for (const c of [...this.connections]) if (c.token === token) this.fail(c, 'NOT_AUTHENTICATED', 'Signed out', CLOSE.notAuthenticated);
  }

  connectionCount(): number {
    return this.connections.size;
  }

  private accept(ws: WebSocket): void {
    const conn: Connection = {
      ws,
      bucket: new TokenBucket(PROTOCOL_LIMITS.connectionBurst, PROTOCOL_LIMITS.connectionPerSecond, this.now),
      outSeq: 0,
      inSeq: 0,
      participantId: undefined,
      token: undefined,
      lastActivityMs: this.now(),
      abuse: 0,
      notifSeq: 0,
      helloTimer: undefined,
    };
    this.connections.add(conn);
    conn.helloTimer = setTimeout(() => {
      if (conn.participantId === undefined) this.fail(conn, 'NOT_AUTHENTICATED', 'hello was not received in time', CLOSE.notAuthenticated);
    }, this.options.timing?.helloTimeoutMs ?? PROTOCOL_LIMITS.helloTimeoutMs);
    ws.on('message', (data, isBinary) => this.onFrame(conn, data, isBinary));
    ws.on('close', () => this.drop(conn));
    ws.on('error', () => this.drop(conn));
  }

  private drop(conn: Connection): void {
    if (!this.connections.delete(conn)) return;
    if (conn.helloTimer) clearTimeout(conn.helloTimer);
    const pid = conn.participantId;
    if (pid === undefined) return;
    const stillOnline = [...this.connections].some((c) => c.participantId === pid);
    const participant = this.options.runtime().season.participants.find((p) => p.id === pid);
    if (participant && !stillOnline) {
      participant.connected = false;
      // An offline founder sleeps at home (MULTIPLAYER 13).
      this.world.onDrop(pid);
    }
  }

  private sweepSilent(): void {
    const limit = this.now() - (this.options.timing?.silenceTimeoutMs ?? PROTOCOL_LIMITS.silenceTimeoutMs);
    for (const c of this.connections) if (c.lastActivityMs < limit) this.fail(c, 'INTERNAL_ERROR', 'Connection silent for too long', CLOSE.silent);
  }

  // ------------------------------------------------------------------ sending
  private send(conn: Connection, type: string, payload: Record<string, unknown>): void {
    if (conn.ws.readyState !== 1) return;
    conn.outSeq += 1;
    const text = JSON.stringify({ v: PROTOCOL_VERSION, type, seq: conn.outSeq, payload });
    if (text.length > PROTOCOL_LIMITS.maxServerFrameBytes) {
      conn.outSeq += 1;
      conn.ws.send(JSON.stringify({ v: PROTOCOL_VERSION, type: 'error', seq: conn.outSeq, payload: { code: 'INTERNAL_ERROR', message: 'Frame too large' } }));
      return;
    }
    conn.ws.send(text);
  }

  private sendError(conn: Connection, code: ProtocolErrorCode, message: string, refSeq?: number): void {
    this.send(conn, 'error', { code, message, ...(refSeq === undefined ? {} : { refSeq }) });
  }

  private fail(conn: Connection, code: ProtocolErrorCode, message: string, closeCode: number): void {
    this.sendError(conn, code, message);
    conn.ws.close(closeCode, code);
  }

  private viewOf(participantId: string): unknown {
    const runtime = this.options.runtime();
    const extras = { msPerDay: this.options.clock().msPerDay, ...this.world.socialExtras(participantId) };
    return buildView(runtime.season, participantId, (id) => runtime.displayName(id), runtime.archivedSeasons(), extras);
  }

  private timing(): Record<string, unknown> {
    const runtime = this.options.runtime();
    const season = runtime.season;
    return {
      tick: runtime.tick,
      gameDate: gameDate(season.day, season.hour ?? 0),
      serverTimeMs: this.now(),
      clock: clockPayload(season, this.options.clock(), this.now()),
    };
  }

  /** The hourly light update: clock plus the founder and social parts of the view (no `view`). */
  private lightUpdate(participantId: string): Record<string, unknown> {
    const runtime = this.options.runtime();
    const name = (id: string) => runtime.displayName(id) ?? runtime.season.participants.find((p) => p.id === id)?.name ?? id;
    const isClaimed = (id: string) => runtime.displayName(id) !== undefined;
    return {
      ...this.timing(),
      light: true,
      founder: founderView(runtime.season, participantId),
      social: socialView(runtime.season, participantId, name, { isClaimed, ...this.world.socialExtras(participantId) }),
    };
  }

  private sendSnapshot(conn: Connection): void {
    const runtime = this.options.runtime();
    const season = runtime.season;
    const clock = this.options.clock();
    this.send(conn, 'season_snapshot', {
      season: {
        id: season.seasonId,
        name: season.seasonId,
        presetId: 'standard',
        status: season.status,
        startTick: 0,
        endTick: season.endDay * 24,
        startedAtMs: clock.startedAtMs,
        msPerTick: clock.msPerDay / 24,
      },
      ...this.timing(),
      view: this.viewOf(conn.participantId as string),
    });
    conn.notifSeq = latestNotificationSeq(season, conn.participantId as string);
  }

  /** Pushes every notification this connection has not been sent yet, oldest first. */
  private pushNotifications(conn: Connection): void {
    const runtime = this.options.runtime();
    const season = runtime.season;
    const mention = mentionName(season, (id) => runtime.displayName(id) ?? season.participants.find((p) => p.id === id)?.name ?? id);
    for (const n of notificationsAfter(season, conn.participantId as string, conn.notifSeq)) {
      this.send(conn, 'notification', { id: n.id, day: n.day, kind: n.kind, severity: n.severity, title: resolveMentions(n.title, mention), body: resolveMentions(n.body, mention) });
      conn.notifSeq = Math.max(conn.notifSeq, notificationSeq(n.id));
    }
  }

  private sendUpdate(conn: Connection): void {
    this.pushNotifications(conn);
    this.send(conn, 'tick_update', { ...this.timing(), view: this.viewOf(conn.participantId as string) });
  }

  /** Pushes the new day to every authenticated connection. */
  broadcastStep(): void {
    for (const c of this.connections) if (c.participantId !== undefined) this.sendUpdate(c);
  }

  /** Every game hour that does not end a day: notifications and a light `tick_update`. */
  broadcastHour(): void {
    for (const c of this.connections) {
      if (c.participantId === undefined) continue;
      this.pushNotifications(c);
      this.send(c, 'tick_update', this.lightUpdate(c.participantId));
    }
  }

  /** A season ended and the next one started: tell everyone, then close so clients log in again. */
  seasonRolled(endedSeasonId: string): void {
    const runtime = this.options.runtime();
    this.world.seasonRolled();
    for (const c of [...this.connections]) {
      if (c.participantId !== undefined) {
        this.send(c, 'season_status', { seasonId: endedSeasonId, status: 'archived', reason: 'season_ended', participantCount: runtime.season.participants.length, nextSeasonId: runtime.season.seasonId });
      }
      c.ws.close(CLOSE.seasonRolled, 'season_ended');
    }
  }

  /** Planned restart: error `SERVER_RESTARTING`, then close every socket. */
  async shutdown(): Promise<void> {
    if (this.heartbeat) clearInterval(this.heartbeat);
    this.world.stop();
    for (const c of [...this.connections]) {
      this.sendError(c, 'SERVER_RESTARTING', 'The server is restarting; reconnect shortly');
      c.ws.close(CLOSE.restarting, 'SERVER_RESTARTING');
    }
    await new Promise<void>((resolve) => this.wss.close(() => resolve()));
    for (const c of this.connections) c.ws.terminate();
    this.connections.clear();
  }

  // ------------------------------------------------------------------ receiving
  private onFrame(conn: Connection, data: RawData, isBinary: boolean): void {
    try {
      this.handleFrame(conn, data, isBinary);
    } catch {
      // A bug while serving one frame must never take the season down.
      this.sendError(conn, 'INTERNAL_ERROR', 'The server could not process this message');
    }
  }

  private handleFrame(conn: Connection, data: RawData, isBinary: boolean): void {
    conn.lastActivityMs = this.now();
    if (isBinary) return this.fail(conn, 'MALFORMED_MESSAGE', 'Binary frames are not accepted', CLOSE.badData);
    const raw = Array.isArray(data) ? Buffer.concat(data) : Buffer.from(data as ArrayBuffer);
    if (raw.length > PROTOCOL_LIMITS.maxClientFrameBytes) return this.fail(conn, 'MESSAGE_TOO_LARGE', 'Frame exceeds 16 KB', CLOSE.tooLarge);
    const decoded = decodeClientFrame(raw.toString('utf8'));
    // Presence samples (10-15 per second) have their own bucket in the world layer.
    const presence = decoded.ok && decoded.message.type === 'presence' && conn.participantId !== undefined;
    if (!presence && !conn.bucket.take()) {
      conn.abuse += 1;
      if (conn.abuse >= 20) return this.fail(conn, 'RATE_LIMITED', 'Too many messages', CLOSE.policy);
      return this.sendError(conn, 'RATE_LIMITED', 'Too many messages');
    }
    if (!decoded.ok) {
      if (decoded.code === 'UNSUPPORTED_VERSION') return this.fail(conn, decoded.code, decoded.message, CLOSE.policy);
      conn.abuse += 1;
      if (conn.abuse >= 20) return this.fail(conn, 'MALFORMED_MESSAGE', 'Too many invalid frames', CLOSE.policy);
      return this.sendError(conn, decoded.code, decoded.message, decoded.seq);
    }
    const message = decoded.message;
    if (message.seq <= conn.inSeq) return this.sendError(conn, 'MALFORMED_MESSAGE', 'Sequence number did not increase', message.seq);
    conn.inSeq = message.seq;
    if (conn.participantId === undefined) {
      if (message.type !== 'hello') return this.fail(conn, 'NOT_AUTHENTICATED', 'Send hello first', CLOSE.notAuthenticated);
      return this.onHello(conn, message);
    }
    this.onMessage(conn, message);
  }

  private onHello(conn: Connection, message: Extract<ClientMessage, { type: 'hello' }>): void {
    const participantId = this.options.sessions.participantOf(message.payload.sessionToken);
    if (participantId === undefined) return this.fail(conn, 'NOT_AUTHENTICATED', 'Session token is not valid; log in again', CLOSE.notAuthenticated);
    // Newest connection wins: an older connection of the same seat is replaced.
    for (const other of this.connections) {
      if (other !== conn && other.participantId === participantId) this.fail(other, 'SESSION_REPLACED', 'A newer connection took over this seat', CLOSE.replaced);
    }
    conn.participantId = participantId;
    conn.token = message.payload.sessionToken;
    if (conn.helloTimer) clearTimeout(conn.helloTimer);
    const runtime = this.options.runtime();
    const participant = runtime.season.participants.find((p) => p.id === participantId);
    if (participant) participant.connected = true;
    this.world.onHello(participantId);
    this.send(conn, 'welcome', {
      userId: participantId,
      displayName: runtime.displayName(participantId) ?? participantId,
      serverVersion: SERVER_VERSION,
      protocol: PROTOCOL_VERSION,
      serverTimeMs: this.now(),
      catalog: { segments: SEGMENT_IDS, commandTypes: COMMAND_TYPES, limits: PROTOCOL_LIMITS },
      seasons: [{ id: runtime.season.seasonId, status: runtime.season.status }],
      participation: { seasonId: runtime.season.seasonId, participantId },
      you: this.world.you(participantId),
    });
    this.sendSnapshot(conn);
  }

  private onMessage(conn: Connection, message: ClientMessage): void {
    const runtime = this.options.runtime();
    switch (message.type) {
      case 'hello':
        return this.sendError(conn, 'MALFORMED_MESSAGE', 'Already authenticated', message.seq);
      case 'ping':
        return this.send(conn, 'pong', { clientTime: message.payload.clientTime, serverTimeMs: this.now() });
      case 'join_season':
      case 'resync':
        if (message.payload.seasonId !== runtime.season.seasonId) return this.sendError(conn, 'SEASON_NOT_FOUND', 'Unknown season', message.seq);
        return this.sendSnapshot(conn);
      case 'command':
        return this.onCommand(conn, message);
      case 'presence':
        return this.world.onPresence(conn.participantId as string, message.payload);
      case 'travel':
        return this.world.onTravel(conn.participantId as string, message.payload);
      case 'chat':
        return this.world.onChat(conn.participantId as string, message.payload, message.seq);
      case 'emote':
        return this.world.onEmote(conn.participantId as string, message.payload, message.seq);
      case 'block':
      case 'mute':
        return this.world.onList(conn.participantId as string, message.type, message.payload, message.seq);
    }
  }

  private onCommand(conn: Connection, message: Extract<ClientMessage, { type: 'command' }>): void {
    const pid = conn.participantId as string;
    let bucket = this.commandBuckets.get(pid);
    if (bucket === undefined) {
      bucket = new TokenBucket(PROTOCOL_LIMITS.commandBurst, PROTOCOL_LIMITS.commandPerSecond, this.now);
      this.commandBuckets.set(pid, bucket);
    }
    const { commandId, type, payload } = message.payload;
    if (!bucket.take()) {
      return this.send(conn, 'command_result', { commandId, type, status: 'rejected', ok: false, code: 'RATE_LIMITED', message: 'Too many commands', error: { code: 'RATE_LIMITED', message: 'Too many commands' }, appliedAfterTick: null, sequence: null });
    }
    // Location and proximity gates for human seats (MULTIPLAYER 13): refused before the log, like a rate limit.
    const refused = this.world.gate(pid, type, payload);
    if (refused !== undefined && !refused.ok) {
      return this.send(conn, 'command_result', { commandId, type, status: 'rejected', ok: false, code: refused.code, message: refused.message, error: { code: refused.code, message: refused.message }, appliedAfterTick: null, sequence: null });
    }
    const outcome = this.options.runtime().submitCommand(pid, commandId, { ...payload, type });
    this.send(conn, 'command_result', wireResult(outcome));
    this.sendUpdate(conn);
  }
}
