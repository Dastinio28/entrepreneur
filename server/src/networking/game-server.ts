/**
 * Authoritative game server v1: HTTP + JSON on localhost (node:http, no dependency).
 *
 * - POST /login   {name, secret}            → {token, participantId}; claims a free human seat or
 *                                              reconnects the seat already owned by that name.
 * - GET  /state   (Authorization: Bearer t)  → the participant's view of the season.
 * - POST /command {type, ...}  (Bearer)      → validated by the season engine; result returned.
 * - GET  /health                             → {ok, seasonId, day}
 *
 * The season clock runs on the server only (fixed interval per game day). Clients never change
 * state directly. Decided by default (night of 22/11): HTTP polling instead of WebSocket for v1,
 * because Node 24 has no built-in WebSocket server and polling once a second is enough for a
 * day-based simulation; the command/state contract stays the same if WebSocket replaces it.
 */
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import type { IncomingMessage, Server, ServerResponse } from 'node:http';
import { join } from 'node:path';
import { runAiAgents } from '../ai/agent.ts';
import { loadSeason, saveSeason } from '../persistence/season-store.ts';
import { applyCommand, createSeason, stepDay } from '../simulation/season/engine.ts';
import type { SeasonState } from '../simulation/season/state.ts';
import { buildView } from './view.ts';
import { computeRankings } from '../simulation/season/ranking.ts';

export interface GameServerOptions {
  readonly dataDir: string;
  readonly port: number;
  readonly host?: string;
  /** Real milliseconds per game day; 0 = manual clock (tests call `advanceDays`). */
  readonly msPerDay: number;
  readonly humanSeats: number;
  readonly seasonLengthDays: number;
  readonly autosaveEveryDays?: number;
}

interface Account {
  readonly participantId: string;
  readonly name: string;
  readonly secretHash: string;
}

interface Registry {
  seasonCounter: number;
  accounts: Account[];
}

const MAX_BODY = 16 * 1024;

function hash(text: string): string {
  return createHash('sha256').update(text).digest('hex');
}

function writeJsonAtomic(path: string, data: unknown): void {
  writeFileSync(`${path}.tmp`, JSON.stringify(data), 'utf8');
  renameSync(`${path}.tmp`, path);
}

const MAX_LOGIN_FAILURES = 5;
const LOGIN_LOCK_MS = 60_000;

export class GameServer {
  readonly options: GameServerOptions;
  season!: SeasonState;
  private registry: Registry;
  private readonly tokens = new Map<string, string>(); // token → participantId
  private http: Server | undefined;
  private timer: NodeJS.Timeout | undefined;

  constructor(options: GameServerOptions) {
    this.options = options;
    mkdirSync(join(options.dataDir, 'archive'), { recursive: true });
    const regPath = join(options.dataDir, 'registry.json');
    this.registry = existsSync(regPath) ? (JSON.parse(readFileSync(regPath, 'utf8')) as Registry) : { seasonCounter: 0, accounts: [] };
    const saved = loadSeason(this.seasonPath);
    if (saved !== undefined && saved.status === 'running') this.season = saved;
    else this.startNewSeason();
  }

  private get seasonPath(): string {
    return join(this.options.dataDir, 'season.json');
  }

  private saveRegistry(): void {
    writeJsonAtomic(join(this.options.dataDir, 'registry.json'), this.registry);
  }

  /** Creates a season with human seats reserved up front; AI fills the rest of the 8 seats. */
  startNewSeason(): void {
    this.registry.seasonCounter += 1;
    const n = this.registry.seasonCounter;
    const humans = Array.from({ length: this.options.humanSeats }, (_, i) => ({ id: `seat${i + 1}`, name: `Open seat ${i + 1}` }));
    this.season = createSeason({ seasonId: `season_${n}`, seed: `local-${n}`, humans, lengthDays: this.options.seasonLengthDays });
    this.registry.accounts = [];
    this.tokens.clear();
    this.saveRegistry();
    saveSeason(this.seasonPath, this.season);
  }

  /** Advances the authoritative clock: AI decisions, then the simulation day; archives at the end. */
  advanceDays(days: number): void {
    for (let i = 0; i < days; i++) {
      if (this.season.status !== 'running') break;
      runAiAgents(this.season);
      stepDay(this.season);
      if (this.season.day % (this.options.autosaveEveryDays ?? 10) === 0) saveSeason(this.seasonPath, this.season);
      if ((this.season.status as string) === 'ended') this.archiveAndRestart();
    }
  }

  private archiveAndRestart(): void {
    const rankings = computeRankings(this.season);
    const humanNames = new Map(this.registry.accounts.map((a) => [a.participantId, a.name]));
    writeJsonAtomic(join(this.options.dataDir, 'archive', `${this.season.seasonId}.json`), {
      seasonId: this.season.seasonId,
      endedDay: this.season.day,
      rankings: rankings.overall.map((r) => ({ ...r, participantName: humanNames.get(r.participantId) ?? r.participantName })),
      secondary: rankings.secondary,
    });
    this.startNewSeason();
  }

  archivedSeasons(): unknown[] {
    const dir = join(this.options.dataDir, 'archive');
    const out: unknown[] = [];
    for (let i = 1; i < this.registry.seasonCounter; i++) {
      const f = join(dir, `season_${i}.json`);
      if (existsSync(f)) out.push(JSON.parse(readFileSync(f, 'utf8')));
    }
    return out;
  }

  async start(): Promise<number> {
    this.http = createServer((req, res) => {
      this.handle(req, res).catch(() => this.send(res, 500, { ok: false, code: 'INTERNAL', message: 'Server error' }));
    });
    await new Promise<void>((resolve) => this.http!.listen(this.options.port, this.options.host ?? '127.0.0.1', 4096, resolve));
    if (this.options.msPerDay > 0) this.timer = setInterval(() => this.advanceDays(1), this.options.msPerDay);
    const address = this.http.address();
    return typeof address === 'object' && address !== null ? address.port : this.options.port;
  }

  async stop(): Promise<void> {
    if (this.timer) clearInterval(this.timer);
    saveSeason(this.seasonPath, this.season);
    await new Promise<void>((resolve) => (this.http ? this.http.close(() => resolve()) : resolve()));
    this.http?.closeAllConnections();
  }

  private send(res: ServerResponse, status: number, body: unknown): void {
    const text = JSON.stringify(body);
    res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
    res.end(text);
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

  /** Wrong-secret counter per account name: MAX_LOGIN_FAILURES in a row lock the name for LOGIN_LOCK_MS. */
  private readonly loginFailures = new Map<string, { fails: number; lockedUntil: number }>();

  private authed(req: IncomingMessage): string | undefined {
    const header = req.headers.authorization ?? '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : '';
    return this.tokens.get(token);
  }

  /** Login or reconnection. A name owns one seat for the whole season, protected by its secret. */
  login(name: unknown, secret: unknown): { ok: true; token: string; participantId: string } | { ok: false; code: string; message: string } {
    if (typeof name !== 'string' || !/^[\p{L}\p{N} ._-]{2,24}$/u.test(name.trim())) return { ok: false, code: 'INVALID_NAME', message: 'Name: 2 to 24 letters or digits' };
    if (typeof secret !== 'string' || secret.length < 8 || secret.length > 128) return { ok: false, code: 'INVALID_SECRET', message: 'Secret: 8 to 128 characters' };
    const clean = name.trim();
    const key = clean.toLowerCase();
    const guard = this.loginFailures.get(key);
    if (guard !== undefined && guard.lockedUntil > Date.now()) return { ok: false, code: 'TOO_MANY_ATTEMPTS', message: 'Too many wrong secrets; try again in a minute' };
    let account = this.registry.accounts.find((a) => a.name.toLowerCase() === key);
    if (account !== undefined) {
      const a = Buffer.from(account.secretHash, 'hex');
      const b = Buffer.from(hash(secret), 'hex');
      if (a.length !== b.length || !timingSafeEqual(a, b)) {
        const fails = (guard?.fails ?? 0) + 1;
        this.loginFailures.set(key, { fails: fails >= MAX_LOGIN_FAILURES ? 0 : fails, lockedUntil: fails >= MAX_LOGIN_FAILURES ? Date.now() + LOGIN_LOCK_MS : 0 });
        return { ok: false, code: 'WRONG_SECRET', message: 'This name is taken' };
      }
      this.loginFailures.delete(key);
    } else {
      const taken = new Set(this.registry.accounts.map((x) => x.participantId));
      const seat = this.season.participants.find((p) => p.kind === 'human' && !taken.has(p.id));
      if (seat === undefined) return { ok: false, code: 'SEASON_FULL', message: 'No free seat in this season' };
      account = { participantId: seat.id, name: clean, secretHash: hash(secret) };
      this.registry.accounts.push(account);
      this.saveRegistry();
    }
    for (const [t, pid] of this.tokens) if (pid === account.participantId) this.tokens.delete(t);
    const token = randomBytes(24).toString('hex');
    this.tokens.set(token, account.participantId);
    const participant = this.season.participants.find((p) => p.id === account.participantId);
    if (participant) participant.connected = true;
    return { ok: true, token, participantId: account.participantId };
  }

  displayName(participantId: string): string | undefined {
    return this.registry.accounts.find((a) => a.participantId === participantId)?.name;
  }

  private async handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (req.method === 'GET' && url.pathname === '/health') {
      return this.send(res, 200, { ok: true, seasonId: this.season.seasonId, day: this.season.day });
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
    if (req.method === 'GET' && url.pathname === '/state') {
      return this.send(res, 200, buildView(this.season, participantId, (id) => this.displayName(id), this.archivedSeasons()));
    }
    if (req.method === 'POST' && url.pathname === '/command') {
      const result = applyCommand(this.season, participantId, body);
      return this.send(res, result.ok ? 200 : 422, result);
    }
    return this.send(res, 404, { ok: false, code: 'NOT_FOUND', message: 'Unknown endpoint' });
  }
}
