#!/usr/bin/env node
// Locates the Godot editor binary and forwards every CLI argument to it.
// Resolution order: GODOT_BIN environment variable, then the default per-user
// install path on Windows, then `godot` on PATH.
// Headless runs use the console build so output and exit codes reach the terminal.
import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

const GODOT_VERSION = '4.7.2';
const args = process.argv.slice(2);
const headless = args.includes('--headless');

function resolveGodot() {
  const fromEnv = process.env.GODOT_BIN;
  if (fromEnv && existsSync(fromEnv)) return fromEnv;
  if (process.platform === 'win32') {
    const localAppData = process.env.LOCALAPPDATA ?? join(homedir(), 'AppData', 'Local');
    const dir = join(localAppData, 'Programs', 'Godot', GODOT_VERSION);
    const consoleExe = join(dir, `Godot_v${GODOT_VERSION}-stable_win64_console.exe`);
    const guiExe = join(dir, `Godot_v${GODOT_VERSION}-stable_win64.exe`);
    if (headless && existsSync(consoleExe)) return consoleExe;
    if (existsSync(guiExe)) return guiExe;
    if (existsSync(consoleExe)) return consoleExe;
  }
  return 'godot';
}

const bin = resolveGodot();
const result = spawnSync(bin, args, { stdio: 'inherit' });
if (result.error) {
  console.error(`[godot] could not start "${bin}": ${result.error.message}`);
  console.error(`[godot] install Godot ${GODOT_VERSION} or set GODOT_BIN to its executable.`);
  process.exit(1);
}
process.exit(result.status ?? 1);
