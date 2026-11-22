import WebSocket from 'ws';

export interface Frame {
  v: number;
  type: string;
  seq: number;
  payload: any;
}

/** A WebSocket test client with an ordered inbox. */
export class TestSocket {
  static readonly all: TestSocket[] = [];
  readonly ws: WebSocket;
  readonly inbox: Frame[] = [];
  readonly raw: string[] = [];
  closed: { code: number; reason: string } | undefined;
  private waiters: (() => void)[] = [];
  private seq = 0;

  constructor(url: string) {
    this.ws = new WebSocket(url);
    this.ws.on('message', (data, isBinary) => {
      if (isBinary) return;
      const text = data.toString();
      this.raw.push(text);
      this.inbox.push(JSON.parse(text) as Frame);
      this.wake();
    });
    this.ws.on('close', (code, reason) => {
      this.closed = { code, reason: reason.toString() };
      this.wake();
    });
    this.ws.on('error', () => undefined);
    TestSocket.all.push(this);
  }

  private wake(): void {
    for (const w of this.waiters.splice(0)) w();
  }

  async open(): Promise<void> {
    if (this.ws.readyState === WebSocket.OPEN) return;
    await new Promise<void>((resolve, reject) => {
      this.ws.once('open', () => resolve());
      this.ws.once('error', reject);
    });
  }

  /** Sends a protocol frame; `seq` increases automatically unless given. */
  send(type: string, payload: unknown, seq?: number): void {
    this.seq = seq ?? this.seq + 1;
    this.ws.send(JSON.stringify({ v: 1, type, seq: this.seq, payload }));
  }

  /** Waits for the next unread frame of `type` (earlier frames of other types are skipped over). */
  async next(type: string, timeoutMs = 3000): Promise<Frame> {
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      const i = this.inbox.findIndex((f) => f.type === type);
      if (i >= 0) return this.inbox.splice(i, 1)[0] as Frame;
      if (this.closed) throw new Error(`socket closed (${this.closed.code}) while waiting for ${type}`);
      const left = deadline - Date.now();
      if (left <= 0) throw new Error(`timeout waiting for ${type}; inbox: ${this.inbox.map((f) => f.type).join(',')}`);
      await new Promise<void>((resolve) => {
        this.waiters.push(resolve);
        setTimeout(resolve, left);
      });
    }
  }

  async waitClosed(timeoutMs = 3000): Promise<{ code: number; reason: string }> {
    const deadline = Date.now() + timeoutMs;
    while (!this.closed) {
      if (Date.now() > deadline) throw new Error('socket did not close');
      await new Promise<void>((resolve) => {
        this.waiters.push(resolve);
        setTimeout(resolve, 50);
      });
    }
    return this.closed;
  }
}


export async function login(http: string, name: string): Promise<string> {
  const res = await fetch(`${http}/login`, { method: 'POST', body: JSON.stringify({ name, secret: `${name}-secret-123` }) });
  return ((await res.json()) as { token: string }).token;
}

/** Connects, says hello and consumes welcome + the first snapshot. */
export async function connect(env: { http: string; ws: string }, name: string, token?: string) {
  const t = token ?? (await login(env.http, name));
  const client = new TestSocket(env.ws);
  await client.open();
  client.send('hello', { sessionToken: t, clientVersion: 'test' });
  const welcome = await client.next('welcome');
  const snapshot = await client.next('season_snapshot');
  return { client, token: t, welcome, snapshot };
}

export const settle = () => new Promise((r) => setTimeout(r, 150));
