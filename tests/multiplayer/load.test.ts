import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { expect, it } from 'vitest';
import { GameServer } from '../../server/src/networking/game-server.ts';

it('serves 25 rounds of concurrent polls and commands from 8 human seats while the clock runs', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-load-'));
  const server = new GameServer({ dataDir: dir, port: 0, msPerDay: 0, humanSeats: 8, seasonLengthDays: 720 });
  const port = await server.start();
  const base = `http://127.0.0.1:${port}`;
  try {
    const tokens: string[] = [];
    for (let i = 0; i < 8; i++) {
      const r = await fetch(`${base}/login`, { method: 'POST', body: JSON.stringify({ name: `Player${i}`, secret: `secret-${i}-xyz` }) });
      tokens.push(((await r.json()) as { token: string }).token);
    }
    expect(server.season.participants.filter((p) => p.kind === 'ai')).toHaveLength(0);
    const started = performance.now();
    const responses: Response[] = [];
    for (let round = 0; round < 25; round++) {
      server.advanceDays(1);
      const requests: Promise<Response>[] = [];
      for (const [i, token] of tokens.entries()) {
        const headers = { authorization: `Bearer ${token}` };
        requests.push(fetch(`${base}/state`, { headers }));
        requests.push(fetch(`${base}/command`, { method: 'POST', headers, body: JSON.stringify(round === 0 ? { type: 'CREATE_COMPANY', name: `Load Co ${i}`, contributionCents: 500_000 } : { type: 'SET_CASH', cents: 1 }) }));
        requests.push(fetch(`${base}/state`, { headers: { authorization: 'Bearer forged' } }));
      }
      // One round = every client polling and acting at once, like a one-second polling tick.
      responses.push(...(await Promise.all(requests)));
    }
    const elapsed = performance.now() - started;
    const codes = responses.map((r) => r.status);
    expect(codes.filter((c) => c === 200).length).toBe(25 * 8 + 8); // all polls + the 8 company creations
    expect(codes.filter((c) => c === 401).length).toBe(25 * 8); // forged tokens
    expect(codes.filter((c) => c === 422).length).toBe(24 * 8); // forged commands refused
    expect(server.season.companies).toHaveLength(8);
    expect(elapsed).toBeLessThan(15_000);
  } finally {
    await server.stop();
    rmSync(dir, { recursive: true, force: true });
  }
});
