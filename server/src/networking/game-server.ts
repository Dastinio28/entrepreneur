/**
 * Authoritative game server: composes the season runtime (clock, persistence), seat sessions, the
 * WebSocket gateway (`/v1/ws`, protocol v1) and the HTTP endpoints.
 *
 * HTTP (node:http, JSON):
 * - GET  /health, /v1/health               liveness
 * - POST /v1/auth/register {email, password, displayName}   creates an account, answers like login
 * - POST /v1/auth/login {email, password}  -> {token, displayName, expiresAt}; the token goes into WS `hello`
 * - POST /v1/auth/logout (Bearer)          revokes the session and closes its sockets (204)
 * - GET  /v1/auth/session (Bearer)         {displayName, expiresAt} of a live account session
 * - POST /login {name, secret}             LEGACY dev login (option legacyLogin / ENTREPRENEUR_LEGACY_LOGIN, default on):
 *                                          claims a free human seat or reconnects the seat owned by that name
 * - GET  /state     (Bearer)               DEPRECATED polling fallback: the participant's view
 * - POST /command   (Bearer)               DEPRECATED fallback: one command, result returned
 * WebSocket: see ws-gateway.ts. The season clock runs on the server only; clients never change state.
 */
import { createServer } from 'node:http';
import type { IncomingMessage, Server, ServerResponse } from 'node:http';
import { AuthService } from '../auth/accounts.ts';
import type { AuthFailure } from '../auth/accounts.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { SeasonRuntime } from './season-runtime.ts';
import type { RuntimeOptions } from './season-runtime.ts';
import { wireResult } from './command-result.ts';
import { Sessions } from './sessions.ts';
import { SERVER_VERSION, WsGateway } from './ws-gateway.ts';
import { clientAddress, startTlsListener } from './tls-listener.ts';
import type { TlsListenerOptions } from './tls-listener.ts';
import type { Server as NetServer } from 'node:net';
import { buildView } from './view.ts';
import { PROTOCOL_LIMITS } from '../../../shared/schemas/protocol/messages.ts';

export interface GameServerOptions {
  readonly dataDir: string;
  readonly port: number;
  readonly host?: string;
  /** Real milliseconds per game day; 0 = manual clock (tests call `advanceDays`). */
  readonly msPerDay: number;
  readonly humanSeats: number;
  readonly seasonLengthDays: number;
  /**
   * Keeps the old `POST /login {name, secret}` working (default true: local single-player and the
   * existing tests). `npm run server` reads `ENTREPRENEUR_LEGACY_LOGIN` (`0` turns it off for a
   * server that other people can reach).
   */
  readonly legacyLogin?: boolean;
  /** Trust X-Forwarded-For from loopback (a local HTTPS proxy such as Tailscale Funnel). */
  readonly trustProxy?: boolean;
  /** Optional encrypted port for players coming through a tunnel (see tls-listener.ts). */
  readonly tls?: TlsListenerOptions;
  /** Wall clock for account sessions and throttling, in epoch ms (tests inject one). */
  readonly now?: () => number;
  /** Snapshot cadence in game days (default 1). */
  readonly snapshotEveryDays?: number;
  /** Protocol timing overrides for tests (hello timeout, silence timeout, sweep interval in ms). */
  readonly protocolTiming?: { readonly helloTimeoutMs?: number; readonly silenceTimeoutMs?: number; readonly sweepIntervalMs?: number };
  /** @deprecated Old name of `snapshotEveryDays`; kept so existing callers keep working. */
  readonly autosaveEveryDays?: number;
  /**
   * Location gates for human seats (contract 3.3): gated commands must be given at their place.
   * Default false so the HTTP/WS tests stay valid; `npm run server` reads ENTREPRENEUR_WORLD_GATES (default on).
   */
  readonly worldGates?: boolean;
  /** Registration window in game days for new seasons (ENTREPRENEUR_REGISTRATION_DAYS; default 14). */
  readonly registrationDays?: number;
  /** Presence broadcast period in ms; default 100 with a real clock, 0 (on demand) with the manual clock. */
  readonly presenceBroadcastMs?: number;
}

const MAX_BODY = 16 * 1024;

function bearer(req: IncomingMessage): string {
  const header = req.headers.authorization ?? '';
  return header.startsWith('Bearer ') ? header.slice(7) : '';
}

function asRecord(body: unknown): Record<string, unknown> {
  return typeof body === 'object' && body !== null && !Array.isArray(body) ? (body as Record<string, unknown>) : {};
}

function authStatus(failure: AuthFailure): number {
  switch (failure.code) {
    case 'INVALID_CREDENTIALS':
      return 401;
    case 'TOO_MANY_ATTEMPTS':
    case 'RATE_LIMITED':
      return 429;
    case 'EMAIL_TAKEN':
      return 409;
    default:
      return 400;
  }
}

export class GameServer {
  readonly options: GameServerOptions;
  readonly runtime: SeasonRuntime;
  readonly sessions: Sessions;
  readonly auth: AuthService;
  readonly gateway: WsGateway;
  private http: Server | undefined;
  private tlsServer: NetServer | undefined;
  /** Bound TLS port once started (undefined without `options.tls`). */
  tlsPort: number | undefined;
  private timer: NodeJS.Timeout | undefined;
  private clockOriginMs = Date.now();
  private stopped = false;

  constructor(options: GameServerOptions) {
    this.options = options;
    const runtimeOptions: RuntimeOptions = {
      dataDir: options.dataDir,
      humanSeats: options.humanSeats,
      seasonLengthDays: options.seasonLengthDays,
      snapshotEveryDays: options.snapshotEveryDays ?? options.autosaveEveryDays ?? 1,
      ...(options.registrationDays === undefined ? {} : { registrationDays: options.registrationDays }),
    };
    this.runtime = new SeasonRuntime(runtimeOptions, {
      onStep: () => this.gateway.broadcastStep(),
      onHour: () => this.gateway.broadcastHour(),
      beforeHour: () => this.gateway.world.reconcileAll(),
      onSeasonRolled: (ended) => {
        this.sessions.clear();
        this.clockOriginMs = Date.now();
        this.gateway.seasonRolled(ended);
      },
    });
    // Epoch ms of game day 0 hour 0, so clients can interpolate the clock (contract 3.1).
    this.clockOriginMs = Date.now() - this.runtime.tick * (options.msPerDay / 24);
    this.auth = new AuthService(this.runtime.global.db, options.now);
    this.auth.purge();
    this.sessions = new Sessions(() => this.runtime, options.now, this.auth);
    this.gateway = new WsGateway({
      runtime: () => this.runtime,
      sessions: this.sessions,
      clock: () => ({ msPerDay: options.msPerDay, startedAtMs: this.clockOriginMs }),
      worldGates: options.worldGates ?? false,
      presenceBroadcastMs: options.presenceBroadcastMs ?? (options.msPerDay > 0 ? PROTOCOL_LIMITS.presenceBroadcastMs : 0),
      ...(options.protocolTiming === undefined ? {} : { timing: options.protocolTiming }),
    });
  }

  get season(): SeasonState {
    return this.runtime.season;
  }

  /** What start-up recovery found (empty for a brand-new data directory). */
  get bootNotes(): readonly string[] {
    return this.runtime.bootNotes;
  }

  advanceDays(days: number): void {
    this.runtime.advanceDays(days);
  }

  /** Advances the clock by game hours (tests; the live server ticks one hour every msPerDay / 24). */
  advanceHours(hours: number): void {
    for (let i = 0; i < hours; i++) this.runtime.advanceHour();
  }

  login(name: unknown, secret: unknown): ReturnType<Sessions['login']> {
    return this.sessions.login(name, secret);
  }

  displayName(participantId: string): string | undefined {
    return this.runtime.displayName(participantId);
  }

  archivedSeasons(): unknown[] {
    return this.runtime.archivedSeasons();
  }

  async start(): Promise<number> {
    this.http = createServer((req, res) => {
      this.handle(req, res).catch(() => this.send(res, 500, { ok: false, code: 'INTERNAL', message: 'Server error' }));
    });
    this.gateway.attach(this.http);
    await new Promise<void>((resolve) => this.http!.listen(this.options.port, this.options.host ?? '127.0.0.1', 4096, resolve));
    if (this.options.tls) {
      const tls = await startTlsListener(this.http, this.options.tls);
      this.tlsServer = tls.server;
      this.tlsPort = tls.port;
    }
    if (this.options.msPerDay > 0) this.timer = setInterval(() => this.runtime.advanceHour(), this.options.msPerDay / 24);
    const address = this.http.address();
    return typeof address === 'object' && address !== null ? address.port : this.options.port;
  }

  async stop(): Promise<void> {
    if (this.stopped) return;
    this.stopped = true;
    if (this.timer) clearInterval(this.timer);
    await this.gateway.shutdown();
    await new Promise<void>((resolve) => (this.tlsServer ? this.tlsServer.close(() => resolve()) : resolve()));
    await new Promise<void>((resolve) => (this.http ? this.http.close(() => resolve()) : resolve()));
    this.http?.closeAllConnections();
    await this.runtime.close();
  }

  private send(res: ServerResponse, status: number, body: unknown, extra: Record<string, string> = {}): void {
    res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...extra });
    res.end(JSON.stringify(body));
  }

  private async readBody(req: IncomingMessage): Promise<unknown> {
    let size = 0;
    const chunks: Buffer[] = [];
    for await (const chunk of req) {
      size += (chunk as Buffer).length;
      if (size > MAX_BODY) throw new Error('too large');
      chunks.push(chunk as Buffer);
    }
    if (chunks.length === 0) return {};
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  }

  private authed(req: IncomingMessage): string | undefined {
    return this.sessions.participantOf(bearer(req));
  }

  private get legacyLogin(): boolean {
    return this.options.legacyLogin ?? true;
  }

  /** Answers register/login: claims the account's seat first; a full season refuses and drops the new token. */
  private accountReply(res: ServerResponse, result: ReturnType<AuthService['login']>): void {
    if (!result.ok) {
      const wait = result.retryAfterSeconds;
      const body = { ok: false, code: result.code, message: result.message, error: { code: result.code, message: result.message }, ...(wait === undefined ? {} : { retryAfterSeconds: wait }) };
      return this.send(res, authStatus(result), body, wait === undefined ? {} : { 'retry-after': String(wait) });
    }
    const participantId = this.sessions.seatOfAccount(result.userId, result.displayName);
    if (participantId === undefined) {
      this.auth.logout(result.token);
      const message = 'Signed in, but this season has no free seat';
      return this.send(res, 403, { ok: false, code: 'SEASON_FULL', message, error: { code: 'SEASON_FULL', message } });
    }
    this.send(res, 200, { ok: true, token: result.token, sessionToken: result.token, userId: result.userId, displayName: result.displayName, expiresAt: result.expiresAt, participantId });
  }

  private async handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (req.method === 'GET' && (url.pathname === '/health' || url.pathname === '/v1/health')) {
      return this.send(res, 200, { ok: true, status: 'ok', seasonId: this.season.seasonId, day: this.season.day, serverVersion: SERVER_VERSION, protocol: 1, auth: { accounts: true, legacyLogin: this.legacyLogin } });
    }
    let body: unknown = {};
    if (req.method === 'POST') {
      if (Number(req.headers['content-length'] ?? 0) > MAX_BODY) {
        res.setHeader('connection', 'close');
        this.send(res, 413, { ok: false, code: 'PAYLOAD_TOO_LARGE', message: 'Body over 16 KiB' });
        req.resume();
        return;
      }
      try {
        body = await this.readBody(req);
      } catch {
        return this.send(res, 400, { ok: false, code: 'BAD_REQUEST', message: 'Invalid JSON body' });
      }
    }
    const ip = clientAddress(req.socket, req.headers['x-forwarded-for'], this.options.trustProxy === true);
    if (req.method === 'POST' && url.pathname === '/v1/auth/register') {
      const b = asRecord(body);
      return this.accountReply(res, this.auth.register(b.email, b.password, b.displayName, ip));
    }
    if (req.method === 'POST' && url.pathname === '/v1/auth/login') {
      const b = asRecord(body);
      return this.accountReply(res, this.auth.login(b.email, b.password, ip));
    }
    if (req.method === 'POST' && url.pathname === '/v1/auth/logout') {
      const token = bearer(req);
      if (token !== '' && this.auth.logout(token)) this.gateway.disconnectToken(token);
      res.writeHead(204, { 'cache-control': 'no-store' });
      return void res.end();
    }
    if (req.method === 'GET' && url.pathname === '/v1/auth/session') {
      const token = bearer(req);
      const identity = this.auth.validate(token);
      if (identity === undefined) return this.send(res, 401, { ok: false, code: 'UNAUTHORIZED', message: 'Sign in again' });
      return this.send(res, 200, { ok: true, userId: identity.userId, displayName: identity.displayName, expiresAt: this.auth.expiryOf(token) });
    }
    if (req.method === 'POST' && url.pathname === '/login') {
      if (!this.legacyLogin) return this.send(res, 403, { ok: false, code: 'LEGACY_LOGIN_DISABLED', message: 'Sign in with an email account' });
      const b = (body ?? {}) as Record<string, unknown>;
      const result = this.login(b.name, b.secret);
      return this.send(res, result.ok ? 200 : result.code === 'TOO_MANY_ATTEMPTS' ? 429 : 403, result);
    }
    const participantId = this.authed(req);
    if (participantId === undefined) return this.send(res, 401, { ok: false, code: 'UNAUTHORIZED', message: 'Log in first' });
    const deprecated = { deprecation: 'true', link: '</v1/ws>; rel="successor-version"' };
    if (req.method === 'GET' && url.pathname === '/state') {
      const extras = { msPerDay: this.options.msPerDay, ...this.gateway.world.socialExtras(participantId) };
      return this.send(res, 200, buildView(this.season, participantId, (id) => this.displayName(id), this.archivedSeasons(), extras), deprecated);
    }
    if (req.method === 'POST' && url.pathname === '/command') {
      // Gated the same way as WebSocket commands: without presence the founder is not at any place.
      const b = asRecord(body);
      const refused = this.gateway.world.gate(participantId, typeof b.type === 'string' ? b.type : '', b);
      if (refused !== undefined && !refused.ok) {
        return this.send(res, 422, { ok: false, type: b.type, status: 'rejected', code: refused.code, message: refused.message, error: { code: refused.code, message: refused.message } }, deprecated);
      }
      const outcome = this.runtime.submitCommand(participantId, undefined, body);
      return this.send(res, outcome.result.ok ? 200 : 422, wireResult(outcome), deprecated);
    }
    return this.send(res, 404, { ok: false, code: 'NOT_FOUND', message: 'Unknown endpoint' });
  }
}
