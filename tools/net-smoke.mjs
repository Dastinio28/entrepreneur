#!/usr/bin/env node
// End-to-end network check: starts a real server on a temp data directory, runs the Godot ApiClient
// against it (client/tests/net_smoke.gd), kills the server process in the middle, restarts it on the
// same data and expects the client to reconnect by itself and find its company again.
//   node tools/net-smoke.mjs
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
// A free port, so a server of another session on the default port never interferes.
const port = await new Promise((resolve) => {
  const probe = createServer();
  probe.listen(0, '127.0.0.1', () => {
    const { port: free } = probe.address();
    probe.close(() => resolve(free));
  });
});
const dataDir = mkdtempSync(join(tmpdir(), 'entrepreneur-smoke-'));
const env = { ...process.env, ENTREPRENEUR_PORT: String(port), ENTREPRENEUR_MS_PER_DAY: '400', ENTREPRENEUR_SEATS: '2', ENTREPRENEUR_DATA: dataDir };

function startServer() {
  const child = spawn(process.execPath, [join(root, 'server', 'src', 'main.ts')], { env, stdio: ['ignore', 'pipe', 'pipe'] });
  child.stdout.on('data', (d) => process.stdout.write(`[server] ${d}`));
  child.stderr.on('data', (d) => process.stderr.write(`[server!] ${d}`));
  return child;
}

let server = startServer();
await new Promise((r) => setTimeout(r, 1500));

const godotArgs = ['tools/godot.mjs', '--headless', '--path', 'client', '--script', 'res://tests/net_smoke.gd'];
const godot = spawn(process.execPath, godotArgs, { cwd: root, env: { ...env, ENTREPRENEUR_SERVER: `http://127.0.0.1:${port}` }, stdio: ['ignore', 'pipe', 'pipe'] });
let passed = false;
let restarted = false;
let buffer = '';
godot.stdout.on('data', (chunk) => {
  buffer += chunk;
  let i;
  while ((i = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, i).trimEnd();
    buffer = buffer.slice(i + 1);
    if (line.includes('SMOKE')) console.log(line);
    if (line.includes('SMOKE_PHASE1_DONE') && !restarted) {
      restarted = true;
      console.log('--- killing the server process (no graceful shutdown) and restarting it ---');
      server.kill('SIGKILL');
      setTimeout(() => {
        server = startServer();
      }, 2500);
    }
    if (line.includes('SMOKE_PASS')) passed = true;
  }
});
godot.stderr.on('data', (d) => process.stderr.write(d));

const code = await new Promise((resolve) => godot.on('exit', resolve));
server.kill('SIGKILL');
await new Promise((r) => setTimeout(r, 500));
rmSync(dataDir, { recursive: true, force: true });
console.log(passed && code === 0 ? 'NET SMOKE PASSED' : `NET SMOKE FAILED (godot exit ${code})`);
process.exit(passed && code === 0 ? 0 : 1);
