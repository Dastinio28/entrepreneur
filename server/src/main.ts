/**
 * Local server entry point: `npm run server`.
 * Env: ENTREPRENEUR_PORT (default 7420), ENTREPRENEUR_MS_PER_DAY (default 5000 = a 24-month
 * season in one hour), ENTREPRENEUR_SEATS (human seats, default 3), ENTREPRENEUR_DATA (data
 * directory, default `server-data`: global.sqlite and seasons/<id>.sqlite with rotating backups),
 * ENTREPRENEUR_LEGACY_LOGIN (`1` default: the old name + secret login stays available for local
 * single-player; set `0` on a server other people can reach so only email accounts can sign in).
 */
import { join } from 'node:path';
import { GameServer } from './networking/game-server.ts';

const server = new GameServer({
  dataDir: process.env.ENTREPRENEUR_DATA ?? join(import.meta.dirname, '..', '..', 'server-data'),
  port: Number(process.env.ENTREPRENEUR_PORT ?? 7420),
  msPerDay: Number(process.env.ENTREPRENEUR_MS_PER_DAY ?? 5000),
  humanSeats: Number(process.env.ENTREPRENEUR_SEATS ?? 3),
  legacyLogin: process.env.ENTREPRENEUR_LEGACY_LOGIN !== '0',
  seasonLengthDays: 720,
});
for (const note of server.bootNotes) console.log(`[boot] ${note}`);
const port = await server.start();
console.log(`ENTREPRENEUR server on http://127.0.0.1:${port} (WebSocket /v1/ws) — ${server.season.seasonId}, day ${server.season.day}`);
let stopping = false;
const shutdown = () => {
  if (stopping) return;
  stopping = true;
  void server.stop().then(() => process.exit(0));
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
