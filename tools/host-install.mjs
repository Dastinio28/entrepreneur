#!/usr/bin/env node
// Installs (or updates) the permanent online server on this PC:
//   %LOCALAPPDATA%\EntrepreneurHost\
//     server\            copy of build/windows/server (portable Node + game server)
//     playitd.exe        playit.gg tunnel agent (official signed build), playit.secret (agent key)
//     host-cert.pem/key  certificate pinned by the game (client/data/online_server.crt)
//     host.ps1           supervisor: keeps the server and the tunnel running, restarts them if they stop
//     logs\              server.log, playitd.log (rotated at 5 MB)
// and a Windows scheduled task "ENTREPRENEUR Online Server" that starts host.ps1 hidden at logon.
//   npm run build:windows && npm run package:windows && npm run host:install
import { cpSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';

const root = join(import.meta.dirname, '..');
const host = join(process.env.LOCALAPPDATA, 'EntrepreneurHost');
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
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*EntrepreneurHost*' -and $_.ProcessId -ne $PID } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
`);

rmSync(join(host, 'server'), { recursive: true, force: true });
cpSync(built, join(host, 'server'), { recursive: true });
mkdirSync(join(host, 'logs'), { recursive: true });

const data = join(process.env.APPDATA, 'Godot', 'app_userdata', 'ENTREPRENEUR', 'server-data');
writeFileSync(join(host, 'host.ps1'), `# ENTREPRENEUR online server supervisor (written by tools/host-install.mjs; do not edit here).
$ErrorActionPreference = 'Continue'
$H = '${host}'
$Logs = Join-Path $H 'logs'
$env:ENTREPRENEUR_PORT = '7420'
$env:ENTREPRENEUR_HOST = '127.0.0.1'
$env:ENTREPRENEUR_TLS_PORT = '7421'
$env:ENTREPRENEUR_TLS_CERT = Join-Path $H 'host-cert.pem'
$env:ENTREPRENEUR_TLS_KEY = Join-Path $H 'host-key.pem'
$env:ENTREPRENEUR_DATA = '${data}'
$env:ENTREPRENEUR_LEGACY_LOGIN = '0'
$env:ENTREPRENEUR_SEATS = '8'

function Rotate($name) {
  $f = Join-Path $Logs $name
  if ((Test-Path $f) -and (Get-Item $f).Length -gt 5MB) { Move-Item $f "$f.1" -Force }
}
function Start-Server {
  Rotate 'server.log'
  Start-Process -FilePath (Join-Path $H 'server\\node.exe') -ArgumentList ('"' + (Join-Path $H 'server\\server\\src\\main.ts') + '"') -WorkingDirectory (Join-Path $H 'server') -WindowStyle Hidden -RedirectStandardOutput (Join-Path $Logs 'server.log') -RedirectStandardError (Join-Path $Logs 'server.err.log') -PassThru
}
function Start-Tunnel {
  Rotate 'playitd.log'
  Start-Process -FilePath (Join-Path $H 'playitd.exe') -ArgumentList @('--secret-path', ('"' + (Join-Path $H 'playit.secret') + '"'), '--platform-docker', '--socket-path', '\\\\.\\pipe\\entrepreneur-playit', '-l', ('"' + (Join-Path $Logs 'playitd.log') + '"')) -WorkingDirectory $H -WindowStyle Hidden -PassThru
}

$server = $null; $tunnel = $null
while ($true) {
  if ($server -eq $null -or $server.HasExited) {
    $busy = Get-NetTCPConnection -LocalPort 7420 -State Listen -ErrorAction SilentlyContinue
    if (-not $busy) { $server = Start-Server }
  }
  if ($tunnel -eq $null -or $tunnel.HasExited) { $tunnel = Start-Tunnel }
  Start-Sleep -Seconds 15
}
`);

ps(`
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "${join(host, 'host.ps1')}"'
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName '${TASK}' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName '${TASK}'
`);
console.log(`Online server installed in ${host} and started (task "${TASK}", at every logon).`);
