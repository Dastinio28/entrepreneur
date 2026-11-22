/**
 * Encrypted listener for players who come from the internet through a tunnel (playit.gg).
 *
 * The tunnel agent runs on the host PC and opens plain TCP connections to this port on
 * 127.0.0.1. Each connection may start with a PROXY protocol header (v1 text or v2 binary, as the
 * tunnel's "Proxy Protocol" option sends) carrying the player's real address; it is read, then
 * the rest of the stream is TLS (the game pins the host certificate). The decrypted socket is
 * handed to the same HTTP server as the local port, so HTTP and the WebSocket upgrade behave the
 * same. The client address seen by rate limits is the PROXY address when present.
 */
import { readFileSync } from 'node:fs';
import { createServer as createNetServer } from 'node:net';
import type { Server as NetServer, Socket } from 'node:net';
import type { Server as HttpServer } from 'node:http';
import { Duplex } from 'node:stream';
import { TLSSocket, createSecureContext } from 'node:tls';

export interface TlsListenerOptions {
  readonly port: number;
  /** Bind address; keep 127.0.0.1 so only the local tunnel agent can connect. */
  readonly host?: string;
  readonly certFile: string;
  readonly keyFile: string;
}

const V2_SIGNATURE = Buffer.from([0x0d, 0x0a, 0x0d, 0x0a, 0x00, 0x0d, 0x0a, 0x51, 0x55, 0x49, 0x54, 0x0a]);
const MAX_HEADER = 536;
const HEADER_TIMEOUT_MS = 5_000;

export type ProxyParse =
  | { readonly state: 'need-more' }
  | { readonly state: 'none' }
  | { readonly state: 'invalid' }
  | { readonly state: 'ok'; readonly address: string | undefined; readonly length: number };

/** Reads a PROXY protocol v1/v2 header at the start of `buf` (pure, for tests). */
export function parseProxyHeader(buf: Buffer): ProxyParse {
  if (buf.length === 0) return { state: 'need-more' };
  // v2: 12-byte signature, version/command, family, 2-byte length, addresses.
  const v2Prefix = Math.min(buf.length, V2_SIGNATURE.length);
  if (buf.subarray(0, v2Prefix).equals(V2_SIGNATURE.subarray(0, v2Prefix))) {
    if (buf.length < 16) return { state: 'need-more' };
    if (buf[12]! >> 4 !== 2) return { state: 'invalid' };
    const len = buf.readUInt16BE(14);
    if (16 + len > MAX_HEADER) return { state: 'invalid' };
    if (buf.length < 16 + len) return { state: 'need-more' };
    const command = buf[12]! & 0x0f;
    const family = buf[13]! >> 4;
    let address: string | undefined;
    if (command === 1 && family === 1 && len >= 12) address = [...buf.subarray(16, 20)].join('.');
    if (command === 1 && family === 2 && len >= 36) {
      const parts: string[] = [];
      for (let i = 0; i < 16; i += 2) parts.push(buf.readUInt16BE(16 + i).toString(16));
      address = parts.join(':');
    }
    return { state: 'ok', address, length: 16 + len };
  }
  // v1: "PROXY TCP4 <src> <dst> <sport> <dport>\r\n"
  const text = 'PROXY ';
  const prefix = buf.subarray(0, Math.min(buf.length, text.length)).toString('latin1');
  if (text.startsWith(prefix)) {
    const end = buf.indexOf('\r\n');
    if (end < 0) return buf.length > 107 ? { state: 'invalid' } : { state: 'need-more' };
    const parts = buf.subarray(0, end).toString('latin1').split(' ');
    const address = parts[1] === 'TCP4' || parts[1] === 'TCP6' ? parts[2] : undefined;
    return { state: 'ok', address, length: end + 2 };
  }
  return { state: 'none' };
}

/**
 * The player's address: the PROXY header one for tunnelled players; with `trustProxy` (a local
 * HTTPS proxy such as Tailscale Funnel in front of the server), the first X-Forwarded-For entry of
 * a request that comes from this PC; else the socket's.
 */
export function clientAddress(socket: Socket, forwardedFor?: string | string[], trustProxy = false): string {
  const tagged = (socket as Socket & { entrepreneurClientIp?: string }).entrepreneurClientIp;
  if (tagged) return tagged;
  const remote = socket.remoteAddress ?? 'unknown';
  const loopback = remote === '127.0.0.1' || remote === '::1' || remote === '::ffff:127.0.0.1';
  const header = Array.isArray(forwardedFor) ? forwardedFor[0] : forwardedFor;
  if (trustProxy && loopback && header) {
    const first = header.split(',')[0]!.trim();
    if (first !== '') return first;
  }
  return remote;
}

/** Starts the TLS port in front of `http`; resolves with the bound port. */
export async function startTlsListener(http: HttpServer, options: TlsListenerOptions): Promise<{ server: NetServer; port: number }> {
  const context = createSecureContext({ cert: readFileSync(options.certFile), key: readFileSync(options.keyFile), minVersion: 'TLSv1.2' });
  const server = createNetServer((raw) => {
    let buffered = Buffer.alloc(0);
    raw.setTimeout(HEADER_TIMEOUT_MS, () => raw.destroy());
    raw.on('error', () => raw.destroy());
    const onData = (chunk: Buffer): void => {
      buffered = Buffer.concat([buffered, chunk]);
      const parsed = parseProxyHeader(buffered);
      if (parsed.state === 'need-more') return;
      raw.off('data', onData);
      raw.pause();
      if (parsed.state === 'invalid') return void raw.destroy();
      const rest = parsed.state === 'ok' ? buffered.subarray(parsed.length) : buffered;
      raw.setTimeout(0);
      // A JS duplex in front of the socket: TLS reads what was already buffered, then the rest.
      const pipe = new Duplex({
        read() { raw.resume(); },
        write(chunk: Buffer, _enc, done) { raw.write(chunk, done); },
        final(done) { raw.end(); done(); },
        destroy(err, done) { raw.destroy(); done(err); },
      });
      raw.on('data', (d: Buffer) => { if (!pipe.push(d)) raw.pause(); });
      raw.on('end', () => pipe.push(null));
      raw.on('close', () => pipe.destroy());
      if (rest.length > 0) pipe.push(rest);
      const secure = new TLSSocket(pipe as unknown as Socket, { isServer: true, secureContext: context });
      const ip = parsed.state === 'ok' ? parsed.address : undefined;
      (secure as TLSSocket & { entrepreneurClientIp?: string }).entrepreneurClientIp = ip ?? raw.remoteAddress ?? 'unknown';
      secure.on('error', () => secure.destroy());
      http.emit('connection', secure);
      raw.resume();
    };
    raw.on('data', onData);
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(options.port, options.host ?? '127.0.0.1', 512, () => resolve());
  });
  const address = server.address();
  return { server, port: typeof address === 'object' && address !== null ? address.port : options.port };
}
