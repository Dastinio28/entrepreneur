import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';
import { connect, login, settle, TestSocket } from './ws-helpers.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];

afterEach(async () => {
  for (const s of TestSocket.all.splice(0)) s.ws.terminate();
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

async function boot(options: { days?: number; dir?: string } = {}) {
  const dir = options.dir ?? mkdtempSync(join(tmpdir(), 'entrepreneur-contracts-'));
  if (!options.dir) dirs.push(dir);
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: options.days ?? 720 });
  servers.push(server);
  const port = await server.start();
  return { server, dir, port, http: `http://127.0.0.1:${port}`, ws: `ws://127.0.0.1:${port}/v1/ws` };
}

let counter = 0;
const uuid = () => `cmd-contract-${Date.now()}-${(counter += 1)}`;

async function command(client: TestSocket, type: string, payload: Record<string, unknown>, commandId = uuid()) {
  client.send('command', { commandId, type, payload });
  return (await client.next('command_result')).payload;
}

/** The next full view the server pushes after a command. */
async function nextView(client: TestSocket) {
  return (await client.next('tick_update')).payload.view;
}

describe('command result contract', () => {
  it('every result carries ok, commandId, type, message, targetId and error as documented', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    const company = await command(client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 });
    expect(company).toMatchObject({ ok: true, type: 'CREATE_COMPANY', message: 'Company founded.', status: 'accepted' });
    expect(company.targetId).toMatch(/^company_/);
    expect(company.error).toBeUndefined();
    const view = await nextView(client);
    const product = await command(client, 'CREATE_PRODUCT', { name: 'Ledger', segments: ['freelancers'], priceCents: 1900 });
    expect(product).toMatchObject({ ok: true, type: 'CREATE_PRODUCT' });
    expect(product.targetId).toMatch(/^product_/);
    const price = await command(client, 'SET_PRODUCT_PRICE', { productId: product.targetId, priceCents: 2500 });
    expect(price).toMatchObject({ ok: true, type: 'SET_PRODUCT_PRICE', message: 'Price updated.' });
    expect(price.targetId).toBeUndefined();
    const bad = await command(client, 'SET_PRODUCT_PRICE', { productId: product.targetId, priceCents: 5 });
    expect(bad).toMatchObject({ ok: false, type: 'SET_PRODUCT_PRICE', code: 'PRICE_RANGE', message: 'Price out of range', error: { code: 'PRICE_RANGE', message: 'Price out of range' } });
    const candidate = view.candidates[0];
    const offer = await command(client, 'MAKE_HIRE_OFFER', { candidateId: candidate.id, salaryCents: candidate.askingSalaryCents });
    expect(offer).toMatchObject({ ok: true, type: 'MAKE_HIRE_OFFER' });
    expect(offer.targetId).toMatch(/^hoffer_/);
    expect(offer.message).toContain(candidate.name);
  });

  it('a repeated command id returns the stored result unchanged, message and targetId included', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    const id = uuid();
    const first = await command(client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 }, id);
    const again = await command(client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 }, id);
    expect(again).toMatchObject({ ok: true, status: 'duplicate', type: 'CREATE_COMPANY', targetId: first.targetId, message: first.message });
  });

  it('the deprecated HTTP command route returns the same contract', async () => {
    const env = await boot();
    const token = await login(env.http, 'Ada');
    const post = async (body: unknown) =>
      (await (await fetch(`${env.http}/command`, { method: 'POST', headers: { authorization: `Bearer ${token}` }, body: JSON.stringify(body) })).json()) as any;
    const ok = await post({ type: 'CREATE_COMPANY', name: 'Ada Labs', contributionCents: 800_000 });
    expect(ok).toMatchObject({ ok: true, type: 'CREATE_COMPANY', message: 'Company founded.' });
    expect(ok.commandId).toMatch(/^http-/);
    expect(ok.targetId).toMatch(/^company_/);
    const bad = await post({ type: 'CREATE_COMPANY', name: 'Again', contributionCents: 800_000 });
    expect(bad).toMatchObject({ ok: false, type: 'CREATE_COMPANY', error: { code: 'ALREADY_FOUNDED' } });
  });

  it('a rate-limited command still answers with the contract fields', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    for (let i = 0; i < 12; i++) client.send('command', { commandId: uuid(), type: 'SET_PRODUCT_PRICE', payload: { productId: 'x', priceCents: 100 } });
    await settle();
    const limited = client.inbox.filter((f) => f.type === 'command_result').map((f) => f.payload).find((p) => p.code === 'RATE_LIMITED');
    expect(limited).toMatchObject({ ok: false, type: 'SET_PRODUCT_PRICE', error: { code: 'RATE_LIMITED' } });
  });
});

describe('notifications over the wire', () => {
  it('pushes each notification once, includes it in the view, and a resync does not push it again', async () => {
    const env = await boot();
    const { client } = await connect(env, 'Ada');
    await command(client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 });
    const candidate = (await nextView(client)).candidates[0];
    await command(client, 'MAKE_HIRE_OFFER', { candidateId: candidate.id, salaryCents: candidate.askingSalaryCents });
    await settle();
    client.inbox.length = 0;
    env.server.advanceDays(3);
    await settle();
    const pushes = client.inbox.filter((f) => f.type === 'notification').map((f) => f.payload);
    expect(pushes.filter((p) => p.kind === 'hire_accepted')).toHaveLength(1);
    const push = pushes.find((p) => p.kind === 'hire_accepted');
    expect(Object.keys(push).sort()).toEqual(['body', 'day', 'id', 'kind', 'severity', 'title']);
    const lastUpdate = client.inbox.filter((f) => f.type === 'tick_update' && f.payload.view !== undefined).at(-1)!.payload.view;
    expect(lastUpdate.notifications.map((n: any) => n.id)).toContain(push.id);
    // The push comes before the update that already lists it, so a client can dedupe by id.
    const order = client.inbox.map((f) => f.type);
    expect(order.indexOf('notification')).toBeLessThan(order.lastIndexOf('tick_update'));
    client.inbox.length = 0;
    env.server.advanceDays(1);
    await settle();
    expect(client.inbox.filter((f) => f.type === 'notification' && f.payload.id === push.id)).toHaveLength(0);
    client.inbox.length = 0;
    client.send('resync', { seasonId: 'season_1' });
    const snap = await client.next('season_snapshot');
    expect(snap.payload.view.notifications.map((n: any) => n.id)).toContain(push.id);
    await settle();
    expect(client.inbox.filter((f) => f.type === 'notification')).toHaveLength(0);
  });

  it('a player who was offline finds the notifications in the snapshot and receives no push for them', async () => {
    const env = await boot();
    const first = await connect(env, 'Ada');
    await command(first.client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 });
    const candidate = (await nextView(first.client)).candidates[0];
    await command(first.client, 'MAKE_HIRE_OFFER', { candidateId: candidate.id, salaryCents: candidate.askingSalaryCents });
    await settle();
    first.client.ws.terminate();
    env.server.advanceDays(4);
    const second = await connect(env, 'Ada', first.token);
    expect(second.snapshot.payload.view.notifications.some((n: any) => n.kind === 'hire_accepted')).toBe(true);
    await settle();
    expect(second.client.inbox.filter((f) => f.type === 'notification')).toHaveLength(0);
  });
});

describe('season result and history', () => {
  it('the last push carries seasonResult; the next season lists the finished one in seasonHistory, also after a restart', async () => {
    const env = await boot({ days: 40 });
    const { client } = await connect(env, 'Ada');
    await command(client, 'CREATE_COMPANY', { name: 'Ada Labs', contributionCents: 800_000 });
    await settle();
    client.inbox.length = 0;
    env.server.advanceDays(40);
    await settle();
    const updates = client.inbox.filter((f) => f.type === 'tick_update' && f.payload.view !== undefined).map((f) => f.payload.view);
    const last = updates.at(-1);
    expect(last.status).toBe('ended');
    expect(last.seasonResult).toMatchObject({ myRank: expect.any(Number), competitors: expect.any(Number), endedDay: 40 });
    expect(last.seasonResult.finalRankings[0]).toMatchObject({ rank: 1, companyName: expect.any(String), isMe: expect.any(Boolean) });
    expect(last.seasonResult.finalRankings.filter((r: any) => r.isMe)).toHaveLength(1);
    expect(last.seasonHistory).toHaveLength(1);
    expect(updates.slice(0, -1).every((v) => v.seasonResult === undefined)).toBe(true);
    // Next season: the same player logs in again and sees the finished season.
    await client.waitClosed();
    const next = await connect(env, 'Ada');
    expect(next.snapshot.payload.view.seasonId).toBe('season_2');
    expect(next.snapshot.payload.view.seasonResult).toBeUndefined();
    const entry = next.snapshot.payload.view.seasonHistory[0];
    expect(entry).toMatchObject({ seasonId: 'season_1', name: 'Season 1', endedDay: 40, rank: expect.any(Number), competitors: expect.any(Number), scorePoints: expect.any(Number), mrrCents: expect.any(Number), valuationCents: expect.any(Number), companyName: 'Ada Labs' });
    expect(entry.rank).toBe(last.seasonResult.myRank);
    await env.server.stop();
    servers.length = 0;
    const again = await boot({ days: 40, dir: env.dir });
    const reborn = await connect(again, 'Ada');
    expect(reborn.snapshot.payload.view.seasonHistory).toHaveLength(1);
    expect(reborn.snapshot.payload.view.seasonHistory[0].companyName).toBe('Ada Labs');
  });

  it('a player with no finished season sees an empty history and no notifications', async () => {
    const env = await boot();
    const { snapshot } = await connect(env, 'Ben');
    expect(snapshot.payload.view.seasonHistory).toEqual([]);
    expect(snapshot.payload.view.notifications).toEqual([]);
  });
});
