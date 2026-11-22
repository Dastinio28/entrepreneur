import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { connect as netConnect } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { connect as tlsConnect } from 'node:tls';
import { afterEach, describe, expect, it } from 'vitest';
import WebSocket from 'ws';
import { GameServer } from '../../server/src/networking/game-server.ts';
import { clientAddress, parseProxyHeader } from '../../server/src/networking/tls-listener.ts';

const FIX = join(import.meta.dirname, '..', 'fixtures', 'tls');
const CERT = join(FIX, 'cert.pem');
const dirs: string[] = [];
const servers: GameServer[] = [];

afterEach(async () => {
  for (const s of servers.splice(0)) await s.stop();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});

async function boot() {
  const dir = mkdtempSync(join(tmpdir(), 'entrepreneur-tls-'));
  dirs.push(dir);
  const server = new GameServer({
    dataDir: dir, port: 0, msPerDay: 0, humanSeats: 2, seasonLengthDays: 720,
    tls: { port: 0, certFile: CERT, keyFile: join(FIX, 'key.pem') },
  });
  servers.push(server);
  await server.start();
  return server.tlsPort!;
}

/** Raw HTTPS GET over a TCP socket that first sends `preface` (a PROXY header), pinning the test cert. */
function getOverTunnel(port: number, path: string, preface: Buffer): Promise<{ status: number; body: string }> {
  return new Promise((resolve, reject) => {
    const raw = netConnect(port, '127.0.0.1', () => {
      raw.write(preface);
      const secure = tlsConnect({ socket: raw, ca: readFileSync(CERT), servername: 'entrepreneur-test', checkServerIdentity: () => undefined }, () => {
        secure.write(`GET ${path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n`);
      });
      let text = '';
      secure.on('data', (d) => (text += d.toString()));
      secure.on('end', () => resolve({ status: Number(text.split(' ')[1]), body: text.slice(text.indexOf('\r\n\r\n') + 4) }));
      secure.on('error', reject);
    });
    raw.on('error', reject);
  });
}

describe('encrypted tunnel port (playit.gg)', () => {
  it('parses PROXY v1 and v2 headers and passes through plain TLS', () => {
    const v1 = Buffer.from('PROXY TCP4 203.0.113.7 127.0.0.1 51000 7421\r\nrest');
    expect(parseProxyHeader(v1)).toEqual({ state: 'ok', address: '203.0.113.7', length: v1.indexOf('rest') });
    const v2 = Buffer.concat([
      Buffer.from([0x0d, 0x0a, 0x0d, 0x0a, 0x00, 0x0d, 0x0a, 0x51, 0x55, 0x49, 0x54, 0x0a, 0x21, 0x11, 0x00, 0x0c]),
      Buffer.from([198, 51, 100, 9, 127, 0, 0, 1, 0xc7, 0x38, 0x1c, 0xfd]),
    ]);
    expect(parseProxyHeader(v2)).toEqual({ state: 'ok', address: '198.51.100.9', length: 28 });
    expect(parseProxyHeader(v2.subarray(0, 10))).toEqual({ state: 'need-more' });
    expect(parseProxyHeader(Buffer.from([0x16, 0x03, 0x01]))).toEqual({ state: 'none' });
  });

  it('serves HTTPS health behind a PROXY header and without one', async () => {
    const port = await boot();
    const withProxy = await getOverTunnel(port, '/health', Buffer.from('PROXY TCP4 203.0.113.7 127.0.0.1 51000 7421\r\n'));
    expect(withProxy.status).toBe(200);
    expect(withProxy.body).toContain('"ok":true');
    const direct = await getOverTunnel(port, '/health', Buffer.alloc(0));
    expect(direct.status).toBe(200);
  });

  it('accepts a WebSocket over TLS (wss) and refuses plain HTTP on that port', async () => {
    const port = await boot();
    const ws = new WebSocket(`wss://127.0.0.1:${port}/v1/ws`, { ca: readFileSync(CERT), rejectUnauthorized: true, checkServerIdentity: (() => undefined) as never });
    await new Promise<void>((resolve, reject) => { ws.once('open', () => resolve()); ws.once('error', reject); });
    ws.terminate();
    const plain = await fetch(`http://127.0.0.1:${port}/health`).then(() => 'answered', () => 'refused');
    expect(plain).toBe('refused');
  });

  it('uses X-Forwarded-For only from loopback and only when the proxy is trusted', () => {
    const local = { remoteAddress: '127.0.0.1' } as never;
    const remote = { remoteAddress: '198.51.100.4' } as never;
    expect(clientAddress(local, '203.0.113.9, 10.0.0.1', true)).toBe('203.0.113.9');
    expect(clientAddress(local, '203.0.113.9', false)).toBe('127.0.0.1');
    expect(clientAddress(remote, '203.0.113.9', true)).toBe('198.51.100.4');
  });
});
