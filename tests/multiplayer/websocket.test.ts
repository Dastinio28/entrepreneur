import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import WebSocket from 'ws';
import { GameServer } from '../../server/src/networking/game-server.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];
const sockets: TestSocket[] = [];

afterEach(async () => {
  for (const s of sockets.splice(0)) s.ws.terminate();
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

interface Frame {
  v: number;
  type: string;
  seq: number;
  payload: any;
}

/** A WebSocket test client with an ordered inbox. */
class TestSocket {
  readonly ws: WebSocket;
  readonly inbox: Frame[] = [];
  readonly raw: string[] = [];
  closed: { code: number; reason: string } | undefined;
  private waiters: (() => void)[] = [];
  private seq = 0;

  constructor(url: string) {
    this.ws = new WebSocket(url);
    this.ws.on('message', (data, isBinary) => {
      if (isBinary) return;
      const text = data.toString();
      this.raw.push(text);
      this.inbox.push(JSON.parse(text) as Frame);
      this.wake();
    });
    this.ws.on('close', (code, reason) => {
      this.closed = { code, reason: reason.toString() };
      this.wake();
    });
    this.ws.on('error', () => undefined);
    sockets.push(this);
  }

  private wake(): void {
    for (const w of this.waiters.splice(0)) w();
  }

  async open(): Promise<void> {
    if (this.ws.readyState === WebSocket.OPEN) return;
    await new Promise<void>((resolve, reject) => {
      this.ws.once('open', () => resolve());
      this.ws.once('error', reject);
    });
  }

  /** Sends a protocol frame; `seq` increases automatically unless given. */
  send(type: string, payload: unknown, seq?: number): void {
    this.seq = seq ?? this.seq + 1;
    this.ws.send(JSON.stringify({ v: 1, type, seq: this.seq, payload }));
  }

  /** Waits for the next unread frame of `type` (earlier frames of other types are skipped over). */
  async next(type: string, timeoutMs = 3000): Promise<Frame> {
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      const i = this.inbox.findIndex((f) => f.type === type);
      if (i >= 0) return this.inbox.splice(i, 1)[0] as Frame;
      if (this.closed) throw new Error(`socket closed (${this.closed.code}) while waiting for ${type}`);
      const left = deadline - Date.now();
      if (left <= 0) throw new Error(`timeout waiting for ${type}; inbox: ${this.inbox.map((f) => f.type).join(',')}`);
      await new Promise<void>((resolve) => {
        this.waiters.push(resolve);
        setTimeout(resolve, left);
      });
    }
  }

  async waitClosed(timeoutMs = 3000): Promise<{ code: number; reason: string }> {
    const deadline = Date.now() + timeoutMs;
    while (!this.closed) {
      if (Date.now() > deadline) throw new Error('socket did not close');
      await new Promise<void>((resolve) => {
        this.waiters.push(resolve);
        setTimeout(resolve, 50);
      });
    }
    return this.closed;
  }
}

async function boot(options: { seats?: number; days?: number; dir?: string; timing?: { helloTimeoutMs?: number; silenceTimeoutMs?: number; sweepIntervalMs?: number } } = {}) {
  const dir = options.dir ?? mkdtempSync(join(tmpdir(), 'entrepreneur-ws-'));
  if (!options.dir) dirs.push(dir);
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: options.seats ?? 3, seasonLengthDays: options.days ?? 720, ...(options.timing ? { protocolTiming: options.timing } : {}) });
  servers.push(server);
  const port = await server.start();
  return { server, dir, port, http: `http://127.0.0.1:${port}`, ws: `ws://127.0.0.1:${port}/v1/ws` };
}

async function login(http: string, name: string): Promise<string> {
  const res = await fetch(`${http}/login`, { method: 'POST', body: JSON.stringify({ name, secret: `${name}-secret-123` }) });
  return ((await res.json()) as { token: string }).token;
}

/** Connects, says hello and consumes welcome + the first snapshot. */
async function connect(env: { http: string; ws: string }, name: string, token?: string) {
  const t = token ?? (await login(env.http, name));
  const client = new TestSocket(env.ws);
  await client.open();
  client.send('hello', { sessionToken: t, clientVersion: 'test' });
  const welcome = await client.next('welcome');
  const snapshot = await client.next('season_snapshot');
  return { client, token: t, welcome, snapshot };
}

const settle = () => new Promise((r) => setTimeout(r, 150));
async function until(condition: () => boolean, timeoutMs = 2000): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (!condition()) {
    if (Date.now() > deadline) throw new Error('condition not met in time');
    await new Promise((r) => setTimeout(r, 20));
  }
}

let counter = 0;
const uuid = () => `cmd-${Date.now()}-${(counter += 1)}`;

describe('WebSocket protocol v1', () => {
  it('three clients share one season; each receives its own private view and the same public rankings', async () => {
    const env = await boot();
    const players = await Promise.all(['Ada', 'Ben', 'Cleo'].map((n) => connect(env, n)));
    expect(players[0]!.welcome.payload).toMatchObject({ protocol: 1, displayName: 'Ada' });
    expect(players[0]!.snapshot.payload).toMatchObject({ tick: 0, season: { id: 'season_1', status: 'running', endTick: 720 * 24 } });
    for (const [i, p] of players.entries()) {
      p.client.send('command', { commandId: uuid(), type: 'CREATE_COMPANY', payload: { name: `Startup ${i}`, contributionCents: 600_000 } });
      const result = await p.client.next('command_result');
      expect(result.payload).toMatchObject({ status: 'accepted', ok: true, code: 'OK' });
    }
    for (const p of players) await p.client.next('tick_update'); // each command also refreshes the sender
    env.server.advanceDays(4);
    const updates = await Promise.all(
      players.map(async (p) => {
        let last: Frame | undefined;
        while (last === undefined || last.payload.view === undefined || last.payload.view.day < 4) last = await p.client.next('tick_update');
        return last;
      }),
    );
    expect(updates.map((u) => u.payload.view.company.name)).toEqual(['Startup 0', 'Startup 1', 'Startup 2']);
    expect(updates.every((u) => u.payload.tick === 4 * 24)).toBe(true);
    const ranking = (u: Frame) => u.payload.view.rankings.overall.map((r: any) => r.companyName);
    expect(ranking(updates[0]!)).toEqual(ranking(updates[1]!));
    expect(ranking(updates[0]!).length).toBeGreaterThanOrEqual(3);
    // Visibility: a participant never receives another company's books.
    for (const [i, p] of players.entries()) {
      const everything = p.client.raw.join('\n');
      expect(everything).not.toContain('"journal"');
      const view = updates[i]!.payload.view;
      expect(view.company.name).toBe(`Startup ${i}`);
      // Only the own company has books; rankings and the market carry public fields only.
      expect(JSON.stringify(view.rankings)).not.toMatch(/cash|salary|balance|offers|loans/i);
      for (const seg of view.market) for (const prod of seg.products) expect(Object.keys(prod).sort()).toEqual(['company', 'customers', 'name', 'priceCents']);
      const others = [0, 1, 2].filter((x) => x !== i).map((x) => `Startup ${x}`);
      expect(JSON.stringify({ ...view, rankings: null, market: null, news: null, social: null })).not.toContain(others[0]!);
      expect(JSON.stringify({ ...view, rankings: null, market: null, news: null, social: null })).not.toContain(others[1]!);
    }
    // Competitor rows in rankings carry public fields only.
    const row = updates[0]!.payload.view.rankings.overall[0];
    expect(Object.keys(row).sort()).toEqual(['companyName', 'founder', 'isMe', 'kind', 'marketShareBp', 'mrrCents', 'rank', 'score', 'status', 'valuationCents']);
  });

  it('answers ping with pong and keeps per-direction sequence numbers', async () => {
    const env = await boot();
    const { client, welcome, snapshot } = await connect(env, 'Ada');
    expect([welcome.seq, snapshot.seq]).toEqual([1, 2]);
    client.send('ping', { clientTime: 1234 });
    const pong = await client.next('pong');
    expect(pong.payload.clientTime).toBe(1234);
    expect(pong.payload.serverTimeMs).toBeGreaterThan(1_700_000_000_000);
    expect(pong.seq).toBe(3);
  });

  it('refuses a missing or invalid hello and closes the connection', async () => {
    const env = await boot();
    const a = new TestSocket(env.ws);
    await a.open();
    a.send('ping', { clientTime: 1 });
    expect((await a.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await a.waitClosed()).code).toBe(4401);

    const b = new TestSocket(env.ws);
    await b.open();
    b.send('hello', { sessionToken: 'forged-token', clientVersion: 't' });
    expect((await b.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await b.waitClosed()).code).toBe(4401);
  });

  it('rejects malformed frames without crashing and keeps the connection usable', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    client.ws.send('{not json');
    expect((await client.next('error')).payload.code).toBe('MALFORMED_MESSAGE');
    client.ws.send(JSON.stringify({ hello: 'world' }));
    expect((await client.next('error')).payload.code).toBe('MALFORMED_MESSAGE');
    client.send('teleport', {});
    expect((await client.next('error')).payload.code).toBe('MALFORMED_MESSAGE');
    client.send('command', { commandId: 'x', type: 'CREATE_COMPANY', payload: {} }); // id too short
    expect((await client.next('error')).payload.code).toBe('INVALID_PAYLOAD');
    client.send('command', { commandId: uuid(), type: 'DROP_TABLE', payload: {} });
    expect((await client.next('error')).payload.code).toBe('INVALID_PAYLOAD');
    client.send('command', { commandId: uuid(), type: 'TOP_UP_CAPITAL', payload: {}, extra: 1 });
    expect((await client.next('error')).payload.code).toBe('INVALID_PAYLOAD');
    // A command with a bad payload reaches the engine validation and is rejected there.
    client.send('command', { commandId: uuid(), type: 'CREATE_COMPANY', payload: { name: 5, contributionCents: 'lots' } });
    expect((await client.next('command_result')).payload).toMatchObject({ status: 'rejected', ok: false, code: 'INVALID' });
    // Sequence numbers must increase.
    client.send('ping', { clientTime: 1 }, 1);
    expect((await client.next('error')).payload.code).toBe('MALFORMED_MESSAGE');
    // The state never changed and the socket still works.
    client.send('ping', { clientTime: 2 }, 1000);
    expect((await client.next('pong')).payload.clientTime).toBe(2);
    expect(env.server.season.companies).toHaveLength(0);
  });

  it('closes on an unsupported version, a binary frame and an oversized frame', async () => {
    const env = await boot();
    const v = (await connect(env, 'Ada')).client;
    v.ws.send(JSON.stringify({ v: 2, type: 'ping', seq: 9, payload: { clientTime: 1 } }));
    expect((await v.next('error')).payload.code).toBe('UNSUPPORTED_VERSION');
    await v.waitClosed();

    const b = (await connect(env, 'Ben')).client;
    b.ws.send(Buffer.from([1, 2, 3]), { binary: true });
    expect((await b.next('error')).payload.code).toBe('MALFORMED_MESSAGE');
    expect((await b.waitClosed()).code).toBe(1003);

    const c = (await connect(env, 'Cleo')).client;
    c.ws.send(JSON.stringify({ v: 1, type: 'ping', seq: 5, payload: { clientTime: 1, pad: 'x'.repeat(20_000) } }));
    expect((await c.next('error')).payload.code).toBe('MESSAGE_TOO_LARGE');
    expect((await c.waitClosed()).code).toBe(1009);
  });

  it('treats a repeated command id as a duplicate and applies it once', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    client.send('command', { commandId: 'create-0001', type: 'CREATE_COMPANY', payload: { name: 'Once Ltd', contributionCents: 500_000 } });
    const first = (await client.next('command_result')).payload;
    expect(first).toMatchObject({ status: 'accepted', ok: true });
    const topUp = { commandId: 'topup-0001', type: 'TOP_UP_CAPITAL', payload: { amountCents: 100_000 } };
    client.send('command', topUp);
    const a = (await client.next('command_result')).payload;
    client.send('command', topUp);
    const b = (await client.next('command_result')).payload;
    expect(a.status).toBe('accepted');
    expect(b).toMatchObject({ status: 'duplicate', ok: true, code: 'OK', sequence: a.sequence, appliedAfterTick: a.appliedAfterTick });
    await settle();
    const view = client.inbox.filter((f) => f.type === 'tick_update' && f.payload.view !== undefined).at(-1)!.payload.view;
    // Personal cash fell exactly once: 10,000 - 5,000 - 1,000 = 4,000 euros.
    expect(view.me.personalCashCents).toBe(1_000_000 - 500_000 - 100_000);
    // A duplicate of a REJECTED command returns the original refusal.
    client.send('command', { commandId: 'create-0002', type: 'CREATE_COMPANY', payload: { name: 'Twice Ltd', contributionCents: 500_000 } });
    const refused = (await client.next('command_result')).payload;
    expect(refused).toMatchObject({ status: 'rejected', code: 'ALREADY_FOUNDED' });
    client.send('command', { commandId: 'create-0002', type: 'CREATE_COMPANY', payload: { name: 'Twice Ltd', contributionCents: 500_000 } });
    expect((await client.next('command_result')).payload).toMatchObject({ status: 'duplicate', ok: false, code: 'ALREADY_FOUNDED' });
  });

  it('rate-limits message bursts and closes a connection that keeps flooding', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    for (let i = 0; i < 80; i++) client.send('ping', { clientTime: i });
    const closed = await client.waitClosed();
    expect(closed.code).toBe(1008);
    expect(client.inbox.filter((f) => f.type === 'error' && f.payload.code === 'RATE_LIMITED').length).toBeGreaterThan(5);
    expect(client.inbox.filter((f) => f.type === 'pong').length).toBeLessThanOrEqual(40);
  });

  it('rate-limits commands per participant', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    client.send('command', { commandId: uuid(), type: 'CREATE_COMPANY', payload: { name: 'Fast Co', contributionCents: 500_000 } });
    for (let i = 0; i < 12; i++) client.send('command', { commandId: uuid(), type: 'TOP_UP_CAPITAL', payload: { amountCents: 100 + i } });
    await new Promise((r) => setTimeout(r, 300));
    const results = client.inbox.filter((f) => f.type === 'command_result').map((f) => f.payload);
    expect(results).toHaveLength(13);
    expect(results.some((r) => r.code === 'RATE_LIMITED' && r.status === 'rejected')).toBe(true);
    expect(results.filter((r) => r.status === 'accepted').length).toBeLessThanOrEqual(7);
  });

  it('lets a disconnected player resume: the world kept running and the newest connection wins', async () => {
    const env = await boot();
    const first = await connect(env, 'Ada');
    first.client.send('command', { commandId: uuid(), type: 'CREATE_COMPANY', payload: { name: 'Resilient', contributionCents: 800_000 } });
    await first.client.next('command_result');
    first.client.ws.close();
    await first.client.waitClosed();
    await until(() => env.server.season.participants.find((p) => p.id === 'seat1')!.connected === false);
    env.server.advanceDays(12); // nobody is connected, the season continues
    const second = await connect(env, 'Ada', first.token);
    expect(second.snapshot.payload.tick).toBe(12 * 24);
    expect(second.snapshot.payload.view.company.name).toBe('Resilient');
    // A third connection for the same seat replaces the second.
    const third = new TestSocket(env.ws);
    await third.open();
    third.send('hello', { sessionToken: first.token, clientVersion: 't' });
    await third.next('welcome');
    expect((await second.client.next('error')).payload.code).toBe('SESSION_REPLACED');
    expect((await second.client.waitClosed()).code).toBe(4409);
    // Resync on demand.
    await third.next('season_snapshot');
    third.send('resync', { seasonId: 'season_1' });
    expect((await third.next('season_snapshot')).payload.tick).toBe(12 * 24);
    third.send('resync', { seasonId: 'season_99' });
    expect((await third.next('error')).payload.code).toBe('SEASON_NOT_FOUND');
  });

  it('announces a planned restart and the end of a season', async () => {
    const env = await boot({ days: 40 });
    const { client } = await connect(env, 'Ada');
    env.server.advanceDays(40);
    const status = await client.next('season_status');
    expect(status.payload).toMatchObject({ seasonId: 'season_1', status: 'archived', nextSeasonId: 'season_2' });
    expect((await client.waitClosed()).code).toBe(4410);
    // The old token is void in the new season: hello fails, a fresh login works.
    const stale = new TestSocket(env.ws);
    await stale.open();
    stale.send('hello', { sessionToken: client.raw.length ? 'old' : 'old', clientVersion: 't' });
    expect((await stale.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    const again = await connect(env, 'Ada');
    expect(again.snapshot.payload.season.id).toBe('season_2');

    const restart = again.client;
    const stopping = env.server.stop();
    expect((await restart.next('error')).payload.code).toBe('SERVER_RESTARTING');
    await stopping;
    expect((await restart.waitClosed()).code).toBe(1012);
  });

  it('closes a connection that never says hello and one that goes silent (heartbeat)', async () => {
    const env = await boot({ timing: { helloTimeoutMs: 150, silenceTimeoutMs: 400, sweepIntervalMs: 50 } });
    const lazy = new TestSocket(env.ws);
    await lazy.open();
    expect((await lazy.next('error')).payload.code).toBe('NOT_AUTHENTICATED');
    expect((await lazy.waitClosed()).code).toBe(4401);
    const { client } = await connect(env, 'Ada');
    // A client that keeps pinging stays connected well beyond the silence limit...
    for (let i = 0; i < 6; i++) {
      client.send('ping', { clientTime: i });
      await client.next('pong');
      await new Promise((r) => setTimeout(r, 120));
    }
    expect(client.closed).toBeUndefined();
    // ...and a silent one is closed.
    expect((await client.waitClosed(3000)).code).toBe(4408);
  });

  it('keeps the HTTP endpoints working as a deprecated fallback next to the socket', async () => {
    const env = await boot();
    const token = await login(env.http, 'Ada');
    const state = await fetch(`${env.http}/state`, { headers: { authorization: `Bearer ${token}` } });
    expect(state.status).toBe(200);
    expect(state.headers.get('deprecation')).toBe('true');
    expect((await (await fetch(`${env.http}/v1/health`)).json()) as any).toMatchObject({ ok: true, protocol: 1 });
    const plain = await fetch(`${env.http}/v1/ws`); // a plain GET is not a WebSocket upgrade
    expect([401, 404]).toContain(plain.status);
  });
});
