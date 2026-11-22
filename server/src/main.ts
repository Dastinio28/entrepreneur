/**
 * Local server entry point: `npm run server`.
 * Env:
 * - ENTREPRENEUR_PORT (default 7420) and ENTREPRENEUR_HOST (bind address, default 127.0.0.1; the
 *   game's "Host for friends" mode sets 0.0.0.0 so friends on the network can join);
 * - ENTREPRENEUR_MS_PER_DAY: real ms per game day (default 300000 = 5 minutes; one game hour is one
 *   tick of 12.5 s); ENTREPRENEUR_SEASON_DAYS: season length in game days (default 720 = 60 real hours);
 * - ENTREPRENEUR_SEATS: human seats (default 3, at most 8); ENTREPRENEUR_REGISTRATION_DAYS: game days
 *   humans may claim a seat before AI stand-ins take the rest (default 14);
 * - ENTREPRENEUR_DATA: data directory (default `server-data`: global.sqlite and seasons/<id>.sqlite with
 *   rotating backups);
 * - ENTREPRENEUR_LEGACY_LOGIN (`1` default: the name + secret login stays available; `0` = email
 *   accounts only);
 * - ENTREPRENEUR_WORLD_GATES (`1` default: hiring, loans, investors, marketing, outsourcing and client
 *   meetings must be done at their place in the city; `0` turns the location gates off);
 * - ENTREPRENEUR_TLS_PORT + ENTREPRENEUR_TLS_CERT + ENTREPRENEUR_TLS_KEY: extra encrypted port on
 *   127.0.0.1 for players coming through a playit.gg tunnel (PROXY protocol accepted), see
 *   docs/MULTIPLAYER.md §16;
 * - ENTREPRENEUR_TRUST_PROXY=1: a local HTTPS proxy (Tailscale Funnel) forwards internet players;
 *   rate limits then use the X-Forwarded-For address of loopback requests (docs/MULTIPLAYER.md §16);
 * - ENTREPRENEUR_PARENT_PID: set by the game when it starts its bundled server (LocalServer autoload);
 *   the server saves and exits by itself within 2 s once that process is gone.
 */
import { join } from 'node:path';
import { GameServer } from './networking/game-server.ts';

function intEnv(name: string, fallback: number, min: number, max: number): number {
  const raw = process.env[name];
  const value = raw === undefined || raw === '' ? fallback : Number(raw);
  if (!Number.isFinite(value)) return fallback;
  return Math.max(min, Math.min(max, Math.round(value)));
}

const host = process.env.ENTREPRENEUR_HOST ?? '127.0.0.1';
const server = new GameServer({
  dataDir: process.env.ENTREPRENEUR_DATA ?? join(import.meta.dirname, '..', '..', 'server-data'),
  port: intEnv('ENTREPRENEUR_PORT', 7420, 0, 65535),
  host,
  msPerDay: intEnv('ENTREPRENEUR_MS_PER_DAY', 300_000, 0, 86_400_000),
  humanSeats: intEnv('ENTREPRENEUR_SEATS', 3, 1, 8),
  legacyLogin: process.env.ENTREPRENEUR_LEGACY_LOGIN !== '0',
  seasonLengthDays: intEnv('ENTREPRENEUR_SEASON_DAYS', 720, 1, 7200),
  registrationDays: intEnv('ENTREPRENEUR_REGISTRATION_DAYS', 14, 0, 720),
  worldGates: process.env.ENTREPRENEUR_WORLD_GATES !== '0',
  trustProxy: process.env.ENTREPRENEUR_TRUST_PROXY === '1',
  ...(process.env.ENTREPRENEUR_TLS_PORT && process.env.ENTREPRENEUR_TLS_CERT && process.env.ENTREPRENEUR_TLS_KEY
    ? { tls: { port: intEnv('ENTREPRENEUR_TLS_PORT', 7421, 1, 65535), certFile: process.env.ENTREPRENEUR_TLS_CERT, keyFile: process.env.ENTREPRENEUR_TLS_KEY } }
    : {}),
});
for (const note of server.bootNotes) console.log(`[boot] ${note}`);
const port = await server.start();
console.log(`ENTREPRENEUR server on http://${host}:${port} (WebSocket /v1/ws) — ${server.season.seasonId}, day ${server.season.day}`);
if (server.tlsPort !== undefined) console.log(`Encrypted port for tunnelled players: 127.0.0.1:${server.tlsPort} (TLS, PROXY protocol accepted).`);
if (host === '0.0.0.0') console.log(`Listening on every network interface: friends join with this computer's address and port ${port}.`);
let stopping = false;
const shutdown = () => {
  if (stopping) return;
  stopping = true;
  void server.stop().then(() => process.exit(0));
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

const parentPid = Number(process.env.ENTREPRENEUR_PARENT_PID ?? '');
if (Number.isInteger(parentPid) && parentPid > 0) {
  setInterval(() => {
    try {
      process.kill(parentPid, 0); // signal 0: only checks that the game process still exists
    } catch {
      console.log('The game that started this server has closed: saving and stopping.');
      shutdown();
    }
  }, 2000).unref();
}
