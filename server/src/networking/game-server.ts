/**
 * Authoritative game server: composes the season runtime (clock, persistence), seat sessions, the
 * WebSocket gateway (`/v1/ws`, protocol v1) and the HTTP endpoints.
 *
 * HTTP (node:http, JSON):
 * - GET  /health, /v1/health               liveness
 * - POST /login {name, secret}             claims a free human seat or reconnects the seat owned by that name
 * - GET  /state     (Bearer)               DEPRECATED polling fallback: the participant's view
 * - POST /command   (Bearer)               DEPRECATED fallback: one command, result returned
 * WebSocket: see ws-gateway.ts. The season clock runs on the server only; clients never change state.
 */
import { createServer } from 'node:http';
import type { IncomingMessage, Server, ServerResponse } from 'node:http';
import type { SeasonState } from '../simulation/season/state.ts';
import { SeasonRuntime } from './season-runtime.ts';
import type { RuntimeOptions } from './season-runtime.ts';
import { wireResult } from './command-result.ts';
import { Sessions } from './sessions.ts';
import { SERVER_VERSION, WsGateway } from './ws-gateway.ts';
import { buildView } from './view.ts';

export interface GameServerOptions {
  readonly dataDir: string;
  readonly port: number;
  readonly host?: string;
  /** Real milliseconds per game day; 0 = manual clock (tests call `advanceDays`). */
  readonly msPerDay: number;
  readonly humanSeats: number;
  readonly seasonLengthDays: number;
  /** Snapshot cadence in game days (default 1). */
  readonly snapshotEveryDays?: number;
  /** Protocol timing overrides for tests (hello timeout, silence timeout, sweep interval in ms). */
  readonly protocolTiming?: { readonly helloTimeoutMs?: number; readonly silenceTimeoutMs?: number; readonly sweepIntervalMs?: number };
  /** @deprecated Old name of `snapshotEveryDays`; kept so existing callers keep working. */
  readonly autosaveEveryDays?: number;
}

const MAX_BODY = 16 * 1024;

export class GameServer {
  readonly options: GameServerOptions;
  readonly runtime: SeasonRuntime;
  readonly sessions: Sessions;
  readonly gateway: WsGateway;
  private http: Server | undefined;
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
    };
    this.runtime = new SeasonRuntime(runtimeOptions, {
      onStep: () => this.gateway.broadcastStep(),
      onSeasonRolled: (ended) => {
        this.sessions.clear();
        this.clockOriginMs = Date.now();
        this.gateway.seasonRolled(ended);
      },
    });
    this.clockOriginMs = Date.now() - this.runtime.season.day * options.msPerDay;
    this.sessions = new Sessions(() => this.runtime);
    this.gateway = new WsGateway({
      runtime: () => this.runtime,
      sessions: this.sessions,
      clock: () => ({ msPerDay: options.msPerDay, startedAtMs: this.clockOriginMs }),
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
    if (this.options.msPerDay > 0) this.timer = setInterval(() => this.advanceDays(1), this.options.msPerDay);
    const address = this.http.address();
    return typeof address === 'object' && address !== null ? address.port : this.options.port;
  }

  async stop(): Promise<void> {
    if (this.stopped) return;
    this.stopped = true;
    if (this.timer) clearInterval(this.timer);
    await this.gateway.shutdown();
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
    const header = req.headers.authorization ?? '';
    return this.sessions.participantOf(header.startsWith('Bearer ') ? header.slice(7) : '');
  }

  private async handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (req.method === 'GET' && (url.pathname === '/health' || url.pathname === '/v1/health')) {
      return this.send(res, 200, { ok: true, status: 'ok', seasonId: this.season.seasonId, day: this.season.day, serverVersion: SERVER_VERSION, protocol: 1 });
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
    if (req.method === 'POST' && url.pathname === '/login') {
      const b = (body ?? {}) as Record<string, unknown>;
      const result = this.login(b.name, b.secret);
      return this.send(res, result.ok ? 200 : result.code === 'TOO_MANY_ATTEMPTS' ? 429 : 403, result);
    }
    const participantId = this.authed(req);
    if (participantId === undefined) return this.send(res, 401, { ok: false, code: 'UNAUTHORIZED', message: 'Log in first' });
    const deprecated = { deprecation: 'true', link: '</v1/ws>; rel="successor-version"' };
    if (req.method === 'GET' && url.pathname === '/state') {
      return this.send(res, 200, buildView(this.season, participantId, (id) => this.displayName(id), this.archivedSeasons()), deprecated);
    }
    if (req.method === 'POST' && url.pathname === '/command') {
      const outcome = this.runtime.submitCommand(participantId, undefined, body);
      return this.send(res, outcome.result.ok ? 200 : 422, wireResult(outcome), deprecated);
    }
    return this.send(res, 404, { ok: false, code: 'NOT_FOUND', message: 'Unknown endpoint' });
  }
}
