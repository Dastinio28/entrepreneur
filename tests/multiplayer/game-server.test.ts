import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];

afterEach(async () => {
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

async function boot(dataDir?: string, seasonLengthDays = 720) {
  const dir = dataDir ?? mkdtempSync(join(tmpdir(), 'entrepreneur-'));
  if (!dataDir) dirs.push(dir);
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 3, seasonLengthDays });
  servers.push(server);
  const port = await server.start();
  return { server, dir, base: `http://127.0.0.1:${port}` };
}

async function call(base: string, path: string, body?: unknown, token?: string) {
  const res = await fetch(base + path, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  return { status: res.status, json: (await res.json()) as any };
}

async function login(base: string, name: string, secret = `${name}-secret-123`) {
  const r = await call(base, '/login', { name, secret });
  return r.json.token as string;
}

describe('multiplayer server', () => {
  it('three clients share one season; each sees only its own books', async () => {
    const { server, base } = await boot();
    const tokens = await Promise.all(['Ada', 'Ben', 'Cleo'].map((n) => login(base, n)));
    expect(tokens.every((t) => typeof t === 'string' && t.length > 20)).toBe(true);
    // A fourth human has no seat: the AI composition is fixed for the season.
    expect((await call(base, '/login', { name: 'Dan', secret: 'dan-secret-1' })).json.code).toBe('SEASON_FULL');
    for (const [i, t] of tokens.entries()) {
      const r = await call(base, '/command', { type: 'CREATE_COMPANY', name: `Startup ${i}`, contributionCents: 600_000 }, t);
      expect(r.json.ok).toBe(true);
    }
    server.advanceDays(5);
    const views = await Promise.all(tokens.map((t) => call(base, '/state', undefined, t)));
    const days = new Set(views.map((v) => v.json.day));
    expect(days).toEqual(new Set([5]));
    expect(views[0]!.json.company.name).toBe('Startup 0');
    expect(views[1]!.json.company.name).toBe('Startup 1');
    expect(views[0]!.json.rankings.overall).toHaveLength(8);
    expect(JSON.stringify(views[0]!.json)).not.toContain('"journal"');
  });

  it('refuses unauthenticated, malformed and invalid commands', async () => {
    const { base } = await boot();
    expect((await call(base, '/state')).status).toBe(401);
    expect((await call(base, '/command', { type: 'CREATE_COMPANY', name: 'X', contributionCents: 1 }, 'forged')).status).toBe(401);
    const t = await login(base, 'Ada');
    expect((await call(base, '/command', { type: 'SET_CASH', cents: 1e12 }, t)).json.code).toBe('UNKNOWN_COMMAND');
    expect((await call(base, '/command', { type: 'CREATE_COMPANY', name: 'Big', contributionCents: 99_000_000 }, t)).json.code).toBe('INSUFFICIENT_PERSONAL_FUNDS');
    const raw = await fetch(`${base}/command`, { method: 'POST', headers: { authorization: `Bearer ${t}` }, body: '{not json' });
    expect(raw.status).toBe(400);
    expect((await call(base, '/login', { name: 'Ada', secret: 'wrong-secret' })).json.code).toBe('WRONG_SECRET');
  });

  it('reconnects a player to the same company and keeps the season through a server restart', async () => {
    const first = await boot();
    const t1 = await login(first.base, 'Ada');
    await call(first.base, '/command', { type: 'CREATE_COMPANY', name: 'Persisted', contributionCents: 700_000 }, t1);
    first.server.advanceDays(40);
    const before = (await call(first.base, '/state', undefined, t1)).json;
    // Disconnect, then reconnect with the same name and secret: new token, same company.
    const t2 = await login(first.base, 'Ada');
    expect(t2).not.toBe(t1);
    expect((await call(first.base, '/state', undefined, t1)).status).toBe(401);
    expect((await call(first.base, '/state', undefined, t2)).json.company.name).toBe('Persisted');
    // Restart the server process on the same data directory.
    await first.server.stop();
    servers.splice(servers.indexOf(first.server), 1);
    const second = await boot(first.dir);
    dirs.push(first.dir);
    expect(second.server.season.day).toBe(40);
    const t3 = await login(second.base, 'Ada');
    const after = (await call(second.base, '/state', undefined, t3)).json;
    expect(after.company.name).toBe('Persisted');
    expect(after.company.balance.cashCents).toBe(before.company.balance.cashCents);
    expect(after.rankings.overall.map((r: any) => r.companyName)).toEqual(before.rankings.overall.map((r: any) => r.companyName));
  });

  it('ends the season, archives the ranking and starts a fresh season', async () => {
    const { server, base } = await boot(undefined, 60);
    const t = await login(base, 'Ada');
    await call(base, '/command', { type: 'CREATE_COMPANY', name: 'Short Run', contributionCents: 500_000 }, t);
    server.advanceDays(60);
    expect(server.season.seasonId).toBe('season_2');
    expect(server.season.day).toBe(0);
    const t2 = await login(base, 'Ada');
    const view = (await call(base, '/state', undefined, t2)).json;
    expect(view.company).toBeNull();
    expect(view.me.personalCashCents).toBe(1_000_000);
    expect(view.archive).toHaveLength(1);
    expect(view.archive[0].rankings.some((r: any) => r.companyName === 'Short Run' && r.participantName === 'Ada')).toBe(true);
  });
});
