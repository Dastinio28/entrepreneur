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

async function boot() {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-sec-'));
  dirs.push(dir);
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: 360 });
  servers.push(server);
  return { server, base: `http://127.0.0.1:${await server.start()}` };
}

async function call(base: string, path: string, body?: unknown, token?: string) {
  const res = await fetch(base + path, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    ...(body === undefined ? {} : { body: typeof body === 'string' ? body : JSON.stringify(body) }),
  });
  return { status: res.status, json: (await res.json()) as any };
}

describe('server security checks', () => {
  it('locks a name after five wrong secrets', async () => {
    const { base } = await boot();
    expect((await call(base, '/login', { name: 'Ada', secret: 'ada-secret-123' })).status).toBe(200);
    for (let i = 0; i < 5; i++) expect((await call(base, '/login', { name: 'Ada', secret: `guess-${i}-xxxx` })).json.code).toBe('WRONG_SECRET');
    const locked = await call(base, '/login', { name: 'ada', secret: 'ada-secret-123' });
    expect(locked.status).toBe(429);
    expect(locked.json.code).toBe('TOO_MANY_ATTEMPTS');
  });

  it('rejects oversized bodies and hostile payloads without changing the books', async () => {
    const { server, base } = await boot();
    const t = (await call(base, '/login', { name: 'Ben', secret: 'ben-secret-123' })).json.token as string;
    expect((await call(base, '/command', { type: 'CREATE_COMPANY', name: 'Ben Co', contributionCents: 500_000 }, t)).json.ok).toBe(true);
    const before = (await call(base, '/state', undefined, t)).json.company;
    const big = await fetch(`${base}/command`, { method: 'POST', headers: { authorization: `Bearer ${t}` }, body: 'x'.repeat(200_000) });
    expect(big.status).toBe(413);
    const hostile = [
      '{"__proto__":{"ok":true},"type":"TOP_UP_CAPITAL","amountCents":1}',
      { type: 'TOP_UP_CAPITAL', amountCents: -500_000 },
      { type: 'TOP_UP_CAPITAL', amountCents: 1e300 },
      { type: 'TOP_UP_CAPITAL', amountCents: '500000' },
      { type: 'SET_MARKETING_BUDGET', productId: { $ne: null }, dailyBudgetCents: 100 },
      { type: 'SET_OUTSOURCED_DEV_BUDGET', monthlyBudgetCents: Number.MAX_SAFE_INTEGER },
      { type: 'CREATE_COMPANY', name: 'Second', contributionCents: 100_000 },
      { type: 'FIRE_EMPLOYEE', employeeId: '../../etc/passwd' },
      [],
      null,
    ];
    for (const body of hostile) {
      const r = await call(base, '/command', body, t);
      if (r.json.ok) expect(body).toBe(hostile[0]); // the proto payload is a valid €0.01 top-up at most
    }
    expect(({} as any).ok).toBeUndefined();
    const after = (await call(base, '/state', undefined, t)).json.company;
    expect(after.name).toBe(before.name);
    expect(after.balance.cashCents - before.balance.cashCents).toBeLessThanOrEqual(1);
    expect(server).toBeDefined();
  });

  it('never accepts a command on behalf of another participant', async () => {
    const { base } = await boot();
    const a = (await call(base, '/login', { name: 'Ada', secret: 'ada-secret-123' })).json;
    const b = (await call(base, '/login', { name: 'Ben', secret: 'ben-secret-123' })).json;
    await call(base, '/command', { type: 'CREATE_COMPANY', name: 'Ada Co', contributionCents: 500_000 }, a.token);
    const r = await call(base, '/command', { type: 'CREATE_COMPANY', name: 'Spoof', contributionCents: 500_000, participantId: a.participantId }, b.token);
    expect(r.json.ok).toBe(true);
    expect((await call(base, '/state', undefined, a.token)).json.company.name).toBe('Ada Co');
    expect((await call(base, '/state', undefined, b.token)).json.company.name).toBe('Spoof');
  });
});
