/**
 * Seat login and session tokens for the local server. A name owns one seat for the whole season,
 * protected by its secret (stored as a SHA-256 hash). Session tokens are random, held in memory
 * only, and a new login invalidates the previous token of the same seat.
 */
import { randomBytes } from 'node:crypto';
import { hashSecret, secretMatches } from '../persistence/global-store.ts';
import type { SeasonRuntime } from './season-runtime.ts';

const MAX_LOGIN_FAILURES = 5;
const LOGIN_LOCK_MS = 60_000;

export type LoginResult =
  | { readonly ok: true; readonly token: string; readonly participantId: string }
  | { readonly ok: false; readonly code: string; readonly message: string };

export class Sessions {
  private readonly tokens = new Map<string, string>(); // token -> participantId
  /** Wrong-secret counter per account name: MAX_LOGIN_FAILURES in a row lock the name for LOGIN_LOCK_MS. */
  private readonly failures = new Map<string, { fails: number; lockedUntil: number }>();
  private readonly runtime: () => SeasonRuntime;
  private readonly now: () => number;

  constructor(runtime: () => SeasonRuntime, now: () => number = Date.now) {
    this.runtime = runtime;
    this.now = now;
  }

  participantOf(token: string): string | undefined {
    return this.tokens.get(token);
  }

  clear(): void {
    this.tokens.clear();
  }

  login(name: unknown, secret: unknown): LoginResult {
    if (typeof name !== 'string' || !/^[\p{L}\p{N} ._-]{2,24}$/u.test(name.trim())) return { ok: false, code: 'INVALID_NAME', message: 'Name: 2 to 24 letters or digits' };
    if (typeof secret !== 'string' || secret.length < 8 || secret.length > 128) return { ok: false, code: 'INVALID_SECRET', message: 'Secret: 8 to 128 characters' };
    const runtime = this.runtime();
    const clean = name.trim();
    const key = clean.toLowerCase();
    const guard = this.failures.get(key);
    if (guard !== undefined && guard.lockedUntil > this.now()) return { ok: false, code: 'TOO_MANY_ATTEMPTS', message: 'Too many wrong secrets; try again in a minute' };
    let account = runtime.accountList().find((a) => a.name.toLowerCase() === key);
    if (account !== undefined) {
      if (!secretMatches(account, secret)) {
        const fails = (guard?.fails ?? 0) + 1;
        this.failures.set(key, { fails: fails >= MAX_LOGIN_FAILURES ? 0 : fails, lockedUntil: fails >= MAX_LOGIN_FAILURES ? this.now() + LOGIN_LOCK_MS : 0 });
        return { ok: false, code: 'WRONG_SECRET', message: 'This name is taken' };
      }
      this.failures.delete(key);
    } else {
      const taken = new Set(runtime.accountList().map((x) => x.participantId));
      const seat = runtime.season.participants.find((p) => p.kind === 'human' && !taken.has(p.id));
      if (seat === undefined) return { ok: false, code: 'SEASON_FULL', message: 'No free seat in this season' };
      account = { participantId: seat.id, name: clean, secretHash: hashSecret(secret) };
      runtime.addAccount(account);
    }
    for (const [t, pid] of this.tokens) if (pid === account.participantId) this.tokens.delete(t);
    const token = randomBytes(24).toString('hex');
    this.tokens.set(token, account.participantId);
    const participant = runtime.season.participants.find((p) => p.id === account.participantId);
    if (participant) participant.connected = true;
    return { ok: true, token, participantId: account.participantId };
  }
}
