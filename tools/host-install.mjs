#!/usr/bin/env node
// Installs (or updates) the permanent online server on this PC:
//   %USERPROFILE%\EntrepreneurHost\
//     server\            copy of build/windows/server (portable Node + game server)
//     playitd.exe        playit.gg tunnel agent (official signed build), playit.secret (agent key)
//     host-cert.pem/key  certificate pinned by the game (client/data/online_server.crt)
//     host-supervisor.mjs supervisor (run by node.exe under conhost --headless): keeps the server and the tunnel running, restarts them if they stop
//     logs\              server.log, playitd.log (rotated at 5 MB)
// and a Windows scheduled task "ENTREPRENEUR Online Server" that starts the supervisor hidden at logon.
//   npm run build:windows && npm run package:windows && npm run host:install
import { cpSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { homedir } from 'node:os';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
// In the user profile, not AppData\Local: apps installed from the Store (MSIX) see a virtualized
// AppData, and the scheduled task must find the same files.
const host = join(homedir(), 'EntrepreneurHost');
const built = join(root, 'build', 'windows', 'server');
const TASK = 'ENTREPRENEUR Online Server';
for (const need of ['playitd.exe', 'playit.secret', 'host-cert.pem', 'host-key.pem']) {
  if (!existsSync(join(host, need))) throw new Error(`Missing ${join(host, need)} (see docs/MULTIPLAYER.md §16).`);
}
if (!existsSync(join(built, 'node.exe'))) throw new Error('Run npm run build:windows && npm run package:windows first.');

const ps = (script) => execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script], { stdio: 'inherit' });

// Stop the running supervisor and its children before replacing files.
ps(`
$t = Get-ScheduledTask -TaskName '${TASK}' -ErrorAction SilentlyContinue
if ($t) { Stop-ScheduledTask -TaskName '${TASK}' -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and ($_.ExecutablePath -like '*\EntrepreneurHost\*' -or $_.CommandLine -like '*host-supervisor.mjs*') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
`);

rmSync(join(host, 'server'), { recursive: true, force: true });
cpSync(built, join(host, 'server'), { recursive: true });
mkdirSync(join(host, 'logs'), { recursive: true });

const data = join(process.env.APPDATA, 'Godot', 'app_userdata', 'ENTREPRENEUR', 'server-data');
rmSync(join(host, 'host.ps1'), { force: true });
writeFileSync(join(host, 'host-supervisor.mjs'), `// ENTREPRENEUR online server supervisor (written by tools/host-install.mjs; do not edit here).
// Keeps the game server and the playit.gg tunnel agent running; restarts them if they stop.
import { spawn } from 'node:child_process';
import { createConnection } from 'node:net';
import { mkdirSync, openSync, renameSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const H = ${JSON.stringify(host)};
const LOGS = join(H, 'logs');
const PIPE = ['', '', '.', 'pipe', 'entrepreneur-playit'].join(String.fromCharCode(92)); // the named pipe of playitd
mkdirSync(LOGS, { recursive: true });
const env = {
  ...process.env,
  ENTREPRENEUR_PORT: '7420',
  ENTREPRENEUR_HOST: '127.0.0.1',
  ENTREPRENEUR_TLS_PORT: '7421',
  ENTREPRENEUR_TLS_CERT: join(H, 'host-cert.pem'),
  ENTREPRENEUR_TLS_KEY: join(H, 'host-key.pem'),
  ENTREPRENEUR_DATA: ${JSON.stringify(data)},
  ENTREPRENEUR_LEGACY_LOGIN: '0',
  ENTREPRENEUR_SEATS: '8',
};
delete env.ENTREPRENEUR_PARENT_PID;

function log(name) {
  const file = join(LOGS, name);
  if (existsSync(file) && statSync(file).size > 5 * 1024 * 1024) renameSync(file, file + '.1');
  return openSync(file, 'a');
}
function portBusy(port) {
  return new Promise((resolve) => {
    const s = createConnection(port, '127.0.0.1');
    s.once('connect', () => { s.destroy(); resolve(true); });
    s.once('error', () => resolve(false));
  });
}
function keep(name, start) {
  let child = null;
  const run = async () => {
    if (child) return;
    child = await start();
    if (!child) { setTimeout(run, 15000); return; }
    child.once('exit', () => { child = null; setTimeout(run, 5000); });
  };
  run();
}
keep('server', async () => {
  if (await portBusy(7420)) return null; // a server already runs (for example started by the game)
  const out = log('server.log');
  return spawn(join(H, 'server', 'node.exe'), [join(H, 'server', 'server', 'src', 'main.ts')], { cwd: join(H, 'server'), env, windowsHide: true, stdio: ['ignore', out, out] });
});
keep('tunnel', async () => {
  const out = log('playitd.out.log');
  return spawn(join(H, 'playitd.exe'), ['--secret-path', join(H, 'playit.secret'), '--platform-docker', '--socket-path', PIPE, '-l', join(LOGS, 'playitd.log')], { cwd: H, windowsHide: true, stdio: ['ignore', out, out] });
});
`);

ps(`
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument '--headless "${join(host, 'server', 'node.exe')}" "${join(host, 'host-supervisor.mjs')}"'
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName '${TASK}' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName '${TASK}'
`);
console.log(`Online server installed in ${host} and started (task "${TASK}", at every logon).`);
