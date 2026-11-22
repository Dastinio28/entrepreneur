import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';
import type { GameServerOptions } from '../../server/src/networking/game-server.ts';
import { openDatabase } from '../../server/src/persistence/sql-client.ts';
import { TestSocket } from '../multiplayer/ws-helpers.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];
afterEach(async () => {
  for (const s of TestSocket.all.splice(0)) s.ws.terminate();
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

async function boot(extra: Partial<GameServerOptions> = {}, dir?: string) {
  const dataDir = dir ?? mkdtempSync(join(tmpdir(), 'entrepreneur-auth-'));
  if (dir === undefined) dirs.push(dataDir);
  const server = new GameServer({ dataDir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: 360, ...extra });
  servers.push(server);
  const port = await server.start();
  return { server, dataDir, http: `http://127.0.0.1:${port}`, ws: `ws://127.0.0.1:${port}/v1/ws` };
}

async function call(base: string, path: string, body?: unknown, token?: string, method?: string) {
  const res = await fetch(base + path, {
    method: method ?? (body === undefined ? 'GET' : 'POST'),
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const text = await res.text();
  return { status: res.status, json: text === '' ? undefined : (JSON.parse(text) as any), headers: res.headers };
}

const PW = 'correct horse battery';
const register = (base: string, email: string, displayName: string, password = PW) => call(base, '/v1/auth/register', { email, password, displayName });

async function hello(env: { ws: string }, token: string) {
  const client = new TestSocket(env.ws);
  await client.open();
  client.send('hello', { sessionToken: token, clientVersion: 'test' });
  return client;
}

describe('POST /v1/auth/*', () => {
  it('registers, logs in and returns {token, displayName, expiresAt}', async () => {
    const env = await boot();
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    expect(reg.status).toBe(200);
    expect(reg.json).toMatchObject({ ok: true, displayName: 'Ada' });
    expect(typeof reg.json.token).toBe('string');
    expect(reg.json.expiresAt).toBeGreaterThan(Date.now());
    const login = await call(env.http, '/v1/auth/login', { email: 'ada@example.com', password: PW });
    expect(login.status).toBe(200);
    expect(login.json.displayName).toBe('Ada');
    expect(login.json.token).not.toBe(reg.json.token);
    // Both tokens drive the same seat.
    expect(login.json.participantId).toBe(reg.json.participantId);
  });

  it('answers wrong password and unknown email identically (401, generic message)', async () => {
    const env = await boot();
    await register(env.http, 'ada@example.com', 'Ada');
    const wrong = await call(env.http, '/v1/auth/login', { email: 'ada@example.com', password: 'wrong password!' });
    const unknown = await call(env.http, '/v1/auth/login', { email: 'ghost@example.com', password: 'wrong password!' });
    expect(wrong.status).toBe(401);
    expect(unknown.status).toBe(401);
    expect(wrong.json).toEqual(unknown.json);
    expect(wrong.json.code).toBe('INVALID_CREDENTIALS');
    expect(JSON.stringify(wrong.json)).not.toContain('ada@example.com');
  });

  it('rejects weak passwords, bad emails and duplicate emails', async () => {
    const env = await boot();
    expect((await register(env.http, 'ada@example.com', 'Ada', 'short')).json.code).toBe('INVALID_PASSWORD');
    expect((await register(env.http, 'not-an-email', 'Ada')).json.code).toBe('INVALID_EMAIL');
    expect((await register(env.http, 'ada@example.com', 'Ada')).status).toBe(200);
    const dup = await register(env.http, 'ada@example.com', 'Ada Again');
    expect(dup.status).toBe(409);
    expect(dup.json.code).toBe('EMAIL_TAKEN');
  });

  it('locks the account after five wrong passwords: 429 with Retry-After', async () => {
    const env = await boot();
    await register(env.http, 'ada@example.com', 'Ada');
    for (let i = 0; i < 5; i++) expect((await call(env.http, '/v1/auth/login', { email: 'ada@example.com', password: `wrong password ${i}` })).status).toBe(401);
    const locked = await call(env.http, '/v1/auth/login', { email: 'ada@example.com', password: PW });
    expect(locked.status).toBe(429);
    expect(locked.json.code).toBe('TOO_MANY_ATTEMPTS');
    expect(Number(locked.headers.get('retry-after'))).toBeGreaterThan(0);
  });

  it('GET /v1/auth/session reports a live token; logout revokes it (204, idempotent)', async () => {
    const env = await boot();
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    const session = await call(env.http, '/v1/auth/session', undefined, reg.json.token);
    expect(session.status).toBe(200);
    expect(session.json).toMatchObject({ displayName: 'Ada', expiresAt: reg.json.expiresAt });
    expect((await call(env.http, '/v1/auth/logout', {}, reg.json.token)).status).toBe(204);
    expect((await call(env.http, '/v1/auth/logout', {}, reg.json.token)).status).toBe(204);
    expect((await call(env.http, '/v1/auth/session', undefined, reg.json.token)).status).toBe(401);
    expect((await call(env.http, '/state', undefined, reg.json.token)).status).toBe(401);
  });

  it('an account token reaches the HTTP fallback and keeps one seat per account', async () => {
    const env = await boot();
    const a = await register(env.http, 'ada@example.com', 'Ada');
    const state = await call(env.http, '/state', undefined, a.json.token);
    expect(state.status).toBe(200);
    const created = await call(env.http, '/command', { type: 'CREATE_COMPANY', name: 'Adaworks', contributionCents: 600_000 }, a.json.token);
    expect(created.json.ok).toBe(true);
    const again = await call(env.http, '/v1/auth/login', { email: 'ada@example.com', password: PW });
    const view = await call(env.http, '/state', undefined, again.json.token);
    expect(view.json.company.name).toBe('Adaworks');
  });

  it('a full season refuses a new account with SEASON_FULL and leaves no live token', async () => {
    const env = await boot({ humanSeats: 1 });
    expect((await register(env.http, 'a@example.com', 'Ada')).status).toBe(200);
    const full = await register(env.http, 'b@example.com', 'Bob');
    expect(full.status).toBe(403);
    expect(full.json.code).toBe('SEASON_FULL');
    const db = openDatabase(join(env.dataDir, 'global.sqlite'));
    const live = db.get<{ n: number }>('SELECT COUNT(*) AS n FROM sessions s JOIN users u ON u.id = s.user_id WHERE u.email = ? AND s.revoked_at_ms IS NULL', 'b@example.com');
    db.close();
    expect(live?.n).toBe(0);
  });

  it('two accounts with the same display name get distinct seat names', async () => {
    const env = await boot();
    await register(env.http, 'a@example.com', 'Sam');
    await register(env.http, 'b@example.com', 'Sam');
    const names = env.server.runtime.accountList().map((a) => a.name);
    expect(new Set(names.map((n) => n.toLowerCase())).size).toBe(2);
  });

  it('sets accountId on the seat participant and stores the seat for the season', async () => {
    const env = await boot();
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    const participant = env.server.season.participants.find((p) => p.id === reg.json.participantId) as { accountId?: string } | undefined;
    expect(participant?.accountId).toBe(reg.json.userId);
    const row = env.server.runtime.global.db.get<{ participant_id: string }>('SELECT participant_id FROM account_seats WHERE user_id = ?', reg.json.userId);
    expect(row?.participant_id).toBe(reg.json.participantId);
  });
});

describe('legacy name + secret login flag', () => {
  it('stays on by default and is advertised by the health endpoint', async () => {
    const env = await boot();
    const r = await call(env.http, '/login', { name: 'Dan', secret: 'dan-secret-123' });
    expect(r.status).toBe(200);
    expect((await call(env.http, '/v1/health')).json.auth).toEqual({ accounts: true, legacyLogin: true });
  });

  it('can be turned off: /login answers 403 LEGACY_LOGIN_DISABLED, accounts still work', async () => {
    const env = await boot({ legacyLogin: false });
    const r = await call(env.http, '/login', { name: 'Dan', secret: 'dan-secret-123' });
    expect(r.status).toBe(403);
    expect(r.json.code).toBe('LEGACY_LOGIN_DISABLED');
    expect((await call(env.http, '/v1/health')).json.auth.legacyLogin).toBe(false);
    expect((await register(env.http, 'ada@example.com', 'Ada')).status).toBe(200);
  });

  it('legacy and account players share the seats of one season', async () => {
    const env = await boot({ humanSeats: 2 });
    expect((await call(env.http, '/login', { name: 'Dan', secret: 'dan-secret-123' })).status).toBe(200);
    expect((await register(env.http, 'ada@example.com', 'Ada')).status).toBe(200);
    expect((await register(env.http, 'bob@example.com', 'Bob')).json.code).toBe('SEASON_FULL');
  });
});

describe('WebSocket hello with an account token', () => {
  it('welcomes a valid account token with the account display name', async () => {
    const env = await boot();
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    const client = await hello(env, reg.json.token);
    const welcome = await client.next('welcome');
    expect(welcome.payload.displayName).toBe('Ada');
    expect(welcome.payload.userId).toBe(reg.json.participantId);
    expect((await client.next('season_snapshot')).payload.view).toBeDefined();
  });

  it('refuses a forged token and a revoked token with NOT_AUTHENTICATED (4401)', async () => {
    const env = await boot();
    const forged = await hello(env, 'f'.repeat(43));
    expect((await forged.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await forged.waitClosed()).code).toBe(4401);
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    await call(env.http, '/v1/auth/logout', {}, reg.json.token);
    const revoked = await hello(env, reg.json.token);
    expect((await revoked.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await revoked.waitClosed()).code).toBe(4401);
  });

  it('no hello at all closes the connection (hello timeout)', async () => {
    const env = await boot({ protocolTiming: { helloTimeoutMs: 150 } });
    const client = new TestSocket(env.ws);
    await client.open();
    expect((await client.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await client.waitClosed()).code).toBe(4401);
  });

  it('logout closes the live socket of that token', async () => {
    const env = await boot();
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    const client = await hello(env, reg.json.token);
    await client.next('season_snapshot');
    await call(env.http, '/v1/auth/logout', {}, reg.json.token);
    expect((await client.waitClosed()).code).toBe(4401);
  });
});

describe('persistence of accounts', () => {
  it('accounts, sessions and seats survive a server restart', async () => {
    const first = await boot();
    const reg = await register(first.http, 'ada@example.com', 'Ada');
    await first.server.stop();
    const second = await boot({}, first.dataDir);
    const state = await call(second.http, '/state', undefined, reg.json.token);
    expect(state.status).toBe(200);
    const login = await call(second.http, '/v1/auth/login', { email: 'ada@example.com', password: PW });
    expect(login.json.participantId).toBe(reg.json.participantId);
  });

  it('an account token stays valid across a season roll and gets a seat in the new season', async () => {
    const env = await boot({ seasonLengthDays: 30 });
    const reg = await register(env.http, 'ada@example.com', 'Ada');
    const firstSeason = env.server.season.seasonId;
    env.server.advanceDays(30);
    expect(env.server.season.seasonId).not.toBe(firstSeason);
    const state = await call(env.http, '/state', undefined, reg.json.token);
    expect(state.status).toBe(200);
    const participant = env.server.season.participants.find((p) => (p as { accountId?: string }).accountId === reg.json.userId);
    expect(participant).toBeDefined();
  });
});
