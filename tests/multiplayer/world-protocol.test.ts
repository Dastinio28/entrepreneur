import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';
import { connect, settle, TestSocket } from './ws-helpers.ts';

const dirs: string[] = [];
const servers: GameServer[] = [];

afterEach(async () => {
  for (const s of TestSocket.all.splice(0)) s.ws.terminate();
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

async function boot() {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-world-'));
  dirs.push(dir);
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: 720, presenceBroadcastMs: 50 });
  servers.push(server);
  const port = await server.start();
  return { server, dir, port, http: `http://127.0.0.1:${port}`, ws: `ws://127.0.0.1:${port}/v1/ws` };
}

const here = { x: 0, z: 0, yaw: 0, anim: 'idle' } as const;

describe('round 4 WebSocket world protocol', () => {
  it('the snapshot and every update carry the server clock; an hour sends a light update', async () => {
    const env = await boot();
    const { client, snapshot } = await connect(env, 'Ada');
    expect(snapshot.payload.season).toMatchObject({ startedAtMs: expect.any(Number), msPerTick: expect.any(Number) });
    expect(snapshot.payload.serverTimeMs).toEqual(expect.any(Number));
    expect(snapshot.payload.clock).toMatchObject({ day: 0, hour: 0, isNight: true, startedAtMs: expect.any(Number) });
    expect(snapshot.payload.view.founder).toMatchObject({ energy: expect.any(Number), physical: expect.any(Number), mental: expect.any(Number) });
    client.inbox.length = 0;
    env.server.advanceHours(2);
    await settle();
    const light = client.inbox.filter((f) => f.type === 'tick_update');
    expect(light.length).toBeGreaterThanOrEqual(2);
    expect(light.at(-1)!.payload).toMatchObject({ light: true, clock: { hour: 2 }, founder: expect.any(Object) });
    expect(light.at(-1)!.payload.view).toBeUndefined();
  });

  it('presence is broadcast to everyone; chat and emotes echo to the sender; block refuses private messages', async () => {
    const env = await boot();
    const ada = await connect(env, 'Ada');
    const ben = await connect(env, 'Ben');
    ada.client.send('presence', here);
    ben.client.send('presence', here);
    await settle();
    const update = ben.client.inbox.filter((f) => f.type === 'presence_update').at(-1);
    expect(update?.payload).toMatchObject({ full: true, serverTimeMs: expect.any(Number), clock: { msPerTick: expect.any(Number) } });
    expect(update!.payload.players.length).toBeGreaterThanOrEqual(2);
    ada.client.inbox.length = 0;
    ada.client.send('chat', { text: 'hello' });
    ada.client.send('emote', { id: 'wave' });
    await settle();
    const own = ada.client.inbox.find((f) => f.type === 'chat_message');
    expect(own?.payload).toMatchObject({ fromName: 'Ada', text: 'hello', scope: 'local' });
    expect(ada.client.inbox.find((f) => f.type === 'emote')?.payload).toMatchObject({ id: 'wave', from: own!.payload.from });
    ben.client.send('block', { participantId: own!.payload.from, on: true });
    await settle();
    await new Promise((r) => setTimeout(r, 1100));
    ada.client.inbox.length = 0;
    const benId = update!.payload.players.find((p: any) => p.id !== own!.payload.from)?.id ?? update!.payload.players[0].id;
    ada.client.send('chat', { text: 'psst', to: benId });
    await settle();
    expect(ada.client.inbox.some((f) => f.type === 'error' && ['BLOCKED', 'CHAT_NOT_ALLOWED'].includes(f.payload.code))).toBe(true);
  });

  it('chat is rate limited and malformed presence is rejected', async () => {
    const env = await boot();
    const ada = (await connect(env, 'Ada')).client;
    ada.send('presence', here);
    for (let i = 0; i < 6; i++) ada.send('chat', { text: `m${i}` });
    await settle();
    expect(ada.inbox.some((f) => f.type === 'error' && f.payload.code === 'RATE_LIMITED')).toBe(true);
    ada.inbox.length = 0;
    ada.send('presence', { x: 'far', z: 0, yaw: 0, anim: 'idle' });
    await settle();
    expect(ada.inbox.some((f) => f.type === 'error')).toBe(true);
  });
});
