/**
 * Local server entry point: `npm run server`.
 * Env: ENTREPRENEUR_PORT (default 7420), ENTREPRENEUR_MS_PER_DAY (default 5000 = a 24-month
 * season in one hour), ENTREPRENEUR_SEATS (human seats, default 3), ENTREPRENEUR_DATA.
 */
import { join } from 'node:path';
import { GameServer } from './networking/game-server.ts';

const server = new GameServer({
  dataDir: process.env.ENTREPRENEUR_DATA ?? join(import.meta.dirname, '..', '..', 'server-data'),
  port: Number(process.env.ENTREPRENEUR_PORT ?? 7420),
  msPerDay: Number(process.env.ENTREPRENEUR_MS_PER_DAY ?? 5000),
  humanSeats: Number(process.env.ENTREPRENEUR_SEATS ?? 3),
  seasonLengthDays: 720,
});
const port = await server.start();
console.log(`ENTREPRENEUR server on http://127.0.0.1:${port} — ${server.season.seasonId}, day ${server.season.day}`);
const shutdown = () => {
  void server.stop().then(() => process.exit(0));
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
