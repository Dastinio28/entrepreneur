#!/usr/bin/env node
// Packages the Windows build so a player only runs ENTREPRENEUR.exe: the exported game plus the
// authoritative server and a portable Node runtime it starts by itself (client LocalServer autoload).
//   npm run package:windows            -> build/windows/ (game + server/) and build/Entrepreneur-windows.zip
//   npm run package:windows -- <zip>   -> also copies the zip to <zip>
import { cpSync, copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, join } from 'node:path';

const root = join(import.meta.dirname, '..');
const out = join(root, 'build', 'windows');
const exe = join(out, 'ENTREPRENEUR.exe');
if (!existsSync(exe)) throw new Error('Run npm run build:windows first (build/windows/ENTREPRENEUR.exe missing).');

const srv = join(out, 'server');
rmSync(srv, { recursive: true, force: true });
mkdirSync(srv, { recursive: true });

// Portable Node runtime: the one running this script (Node >= 24 strips TypeScript types natively).
copyFileSync(process.execPath, join(srv, 'node.exe'));
const nodeLicense = join(dirname(process.execPath), 'LICENSE');
if (existsSync(nodeLicense)) copyFileSync(nodeLicense, join(srv, 'NODE-LICENSE.txt'));

// Server sources keep the repository layout (server/src, shared, data) so relative paths still work.
const app = srv;
const skip = (p) => !/[\/](tests?|__tests__)[\/]|\.test\.ts$/.test(p);
cpSync(join(root, 'server', 'src'), join(app, 'server', 'src'), { recursive: true, filter: skip });
cpSync(join(root, 'shared'), join(app, 'shared'), { recursive: true, filter: skip });
cpSync(join(root, 'data'), join(app, 'data'), { recursive: true });

// Runtime dependencies only (and theirs), read from package.json.
const pkg = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
const seen = new Set();
const copyDep = (name) => {
  if (seen.has(name)) return;
  seen.add(name);
  const from = join(root, 'node_modules', name);
  if (!existsSync(from)) throw new Error(`Missing dependency ${name}: run npm install.`);
  cpSync(from, join(app, 'node_modules', name), { recursive: true });
  const sub = JSON.parse(readFileSync(join(from, 'package.json'), 'utf8'));
  for (const dep of Object.keys(sub.dependencies ?? {})) copyDep(dep);
};
for (const dep of Object.keys(pkg.dependencies ?? {})) copyDep(dep);
writeFileSync(
  join(app, 'package.json'),
  JSON.stringify({ name: 'entrepreneur-server', private: true, type: 'module', version: pkg.version, dependencies: pkg.dependencies }, null, 2),
);
writeFileSync(
  join(out, 'README.txt'),
  [
    'ENTREPRENEUR',
    '',
    'Double-click ENTREPRENEUR.exe. Nothing else to install.',
    '',
    'The welcome screen offers four ways to play:',
    '- Play online: the shared city on the internet (encrypted). Create an account and play.',
    '- On this PC: the game starts its own server in the background (folder "server").',
    '- Host for friends: same, open to your local network; give friends the address shown.',
    '  Windows may ask to allow "node.exe" through the firewall: accept for private networks.',
    '- Join a friend: type the address your friend shows (for example 192.168.1.20:7420).',
    '',
    'Saves live in %APPDATA%\Godot\app_userdata\ENTREPRENEUR\server-data and survive updates.',
    'Keep the "server" folder next to ENTREPRENEUR.exe.',
    '',
  ].join('\r\n'),
);

// Zip with the bsdtar shipped with Windows 10+.
const zip = join(root, 'build', 'Entrepreneur-windows.zip');
rmSync(zip, { force: true });
execFileSync(join(process.env.SystemRoot ?? 'C:\Windows', 'System32', 'tar.exe'), ['-a', '-c', '-f', zip, '-C', out, 'ENTREPRENEUR.exe', 'README.txt', 'server'], { stdio: 'inherit' });
const target = process.argv[2];
if (target) {
  mkdirSync(dirname(target), { recursive: true });
  copyFileSync(zip, target);
}
console.log(`Packaged ${zip}${target ? ` -> ${target}` : ''}`);
