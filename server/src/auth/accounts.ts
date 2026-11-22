/**
 * Email + password accounts and opaque session tokens (docs/MULTIPLAYER.md section 3.1).
 *
 * - Passwords: argon2id (`passwords.ts`), at least 10 characters.
 * - Session tokens: 32 random bytes (256 bits, base64url), shown once to the client. Only the SHA-256
 *   hash is stored (`sessions.token_hash`). Expiry is 30 days, sliding: a token used after more than
 *   `SLIDE_AFTER_MS` since its last use is renewed for another 30 days. Logout revokes the row.
 * - Wrong email and wrong password give the same `INVALID_CREDENTIALS` answer and the same cost.
 * - Throttling: per IP (sliding window, in memory) and per account (5 failures in a row lock the
 *   account for 15 minutes; the counter is stored, so a restart does not reset it). The lock is
 *   tracked for unknown emails too, so the answer never tells whether an email is registered.
 *
 * The clock is injected (`now`) so tests do not need real time.
 */
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import type { SqlClient } from '../persistence/sql-client.ts';
import { burnVerification, hashPassword, needsRehash, PASSWORD_MAX_LENGTH, PASSWORD_MIN_LENGTH, verifyPassword } from './passwords.ts';

export const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000;
/** A token used again after this long is renewed (sliding expiry) and its `last_seen` updated. */
export const SLIDE_AFTER_MS = 10 * 60 * 1000;
export const ACCOUNT_LOCK_AFTER = 5;
export const ACCOUNT_LOCK_MS = 15 * 60 * 1000;
export const IP_LOGIN_LIMIT = { max: 30, windowMs: 10 * 60 * 1000 } as const;
export const IP_REGISTER_LIMIT = { max: 10, windowMs: 60 * 60 * 1000 } as const;
export const DISPLAY_NAME_PATTERN = /^[\p{L}\p{N} ._-]{2,24}$/u;
const EMAIL_PATTERN = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/;

export type AuthErrorCode =
  | 'INVALID_EMAIL'
  | 'INVALID_PASSWORD'
  | 'INVALID_NAME'
  | 'EMAIL_TAKEN'
  | 'INVALID_CREDENTIALS'
  | 'TOO_MANY_ATTEMPTS'
  | 'RATE_LIMITED';

export interface AuthFailure {
  readonly ok: false;
  readonly code: AuthErrorCode;
  readonly message: string;
  /** Seconds the caller should wait (lockouts and rate limits). */
  readonly retryAfterSeconds?: number;
}

export interface AuthSuccess {
  readonly ok: true;
  readonly userId: string;
  readonly displayName: string;
  readonly token: string;
  readonly expiresAt: number;
}

export type AuthResult = AuthSuccess | AuthFailure;

export interface AuthIdentity {
  readonly userId: string;
  readonly displayName: string;
}

interface UserRow {
  id: string;
  email: string;
  password_hash: string;
  display_name: string;
  failed_logins: number;
  locked_until_ms: number;
  disabled_at_ms: number | null;
}

export function normalizeEmail(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const email = raw.trim().toLowerCase();
  return email.length <= 254 && EMAIL_PATTERN.test(email) ? email : undefined;
}

export function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

/** Sliding-window counter per key (an IP address). */
class WindowLimiter {
  private readonly hits = new Map<string, number[]>();

  /** Records an attempt; false when the key already used its quota inside the window. */
  take(key: string, limit: { readonly max: number; readonly windowMs: number }, nowMs: number): boolean {
    const recent = (this.hits.get(key) ?? []).filter((t) => t > nowMs - limit.windowMs);
    if (recent.length >= limit.max) {
      this.hits.set(key, recent);
      return false;
    }
    recent.push(nowMs);
    this.hits.set(key, recent);
    if (this.hits.size > 10_000) this.prune(nowMs, limit.windowMs);
    return true;
  }

  retryAfterSeconds(key: string, limit: { readonly windowMs: number }, nowMs: number): number {
    const oldest = this.hits.get(key)?.[0] ?? nowMs;
    return Math.max(1, Math.ceil((oldest + limit.windowMs - nowMs) / 1000));
  }

  private prune(nowMs: number, windowMs: number): void {
    for (const [key, times] of this.hits) if ((times[times.length - 1] ?? 0) <= nowMs - windowMs) this.hits.delete(key);
  }
}

export class AuthService {
  private readonly db: SqlClient;
  private readonly now: () => number;
  private readonly loginByIp = new WindowLimiter();
  private readonly registerByIp = new WindowLimiter();
  /** Failure counters for emails that are not registered (same lock rule as real accounts). */
  private readonly unknownFailures = new Map<string, { fails: number; lockedUntil: number }>();

  constructor(db: SqlClient, now: () => number = Date.now) {
    this.db = db;
    this.now = now;
  }

  register(emailRaw: unknown, password: unknown, displayNameRaw: unknown, ip: string): AuthResult {
    const nowMs = this.now();
    if (!this.registerByIp.take(ip, IP_REGISTER_LIMIT, nowMs)) {
      return { ok: false, code: 'RATE_LIMITED', message: 'Too many sign-ups from this address; try again later', retryAfterSeconds: this.registerByIp.retryAfterSeconds(ip, IP_REGISTER_LIMIT, nowMs) };
    }
    const email = normalizeEmail(emailRaw);
    if (email === undefined) return { ok: false, code: 'INVALID_EMAIL', message: 'Enter a valid email address' };
    const bad = passwordProblem(password);
    if (bad !== undefined) return { ok: false, code: 'INVALID_PASSWORD', message: bad };
    const displayName = typeof displayNameRaw === 'string' ? displayNameRaw.trim() : '';
    if (!DISPLAY_NAME_PATTERN.test(displayName)) return { ok: false, code: 'INVALID_NAME', message: 'Display name: 2 to 24 letters or digits' };
    const hash = hashPassword(password as string);
    const userId = `user_${randomUUID()}`;
    try {
      this.db.run('INSERT INTO users (id, email, password_hash, display_name, created_at_ms) VALUES (?, ?, ?, ?, ?)', userId, email, hash, displayName, nowMs);
    } catch {
      return { ok: false, code: 'EMAIL_TAKEN', message: 'This email already has an account; sign in instead' };
    }
    return { ok: true, userId, displayName, ...this.openSession(userId, nowMs) };
  }

  login(emailRaw: unknown, password: unknown, ip: string): AuthResult {
    const nowMs = this.now();
    if (!this.loginByIp.take(ip, IP_LOGIN_LIMIT, nowMs)) {
      return { ok: false, code: 'RATE_LIMITED', message: 'Too many attempts from this address; try again later', retryAfterSeconds: this.loginByIp.retryAfterSeconds(ip, IP_LOGIN_LIMIT, nowMs) };
    }
    const email = normalizeEmail(emailRaw);
    const pw = typeof password === 'string' && password.length <= PASSWORD_MAX_LENGTH ? password : undefined;
    if (email === undefined || pw === undefined) {
      burnVerification(typeof password === 'string' ? password.slice(0, PASSWORD_MAX_LENGTH) : '');
      return invalidCredentials();
    }
    const row = this.db.get<UserRow>('SELECT id, email, password_hash, display_name, failed_logins, locked_until_ms, disabled_at_ms FROM users WHERE email = ?', email);
    const lockedUntil = row?.locked_until_ms ?? this.unknownFailures.get(email)?.lockedUntil ?? 0;
    if (lockedUntil > nowMs) {
      burnVerification(pw);
      return { ok: false, code: 'TOO_MANY_ATTEMPTS', message: 'Too many wrong passwords; try again in a few minutes', retryAfterSeconds: Math.ceil((lockedUntil - nowMs) / 1000) };
    }
    if (row === undefined || row.disabled_at_ms !== null) {
      burnVerification(pw);
      this.noteFailure(email, undefined, nowMs);
      return invalidCredentials();
    }
    if (!verifyPassword(pw, row.password_hash)) {
      this.noteFailure(email, row, nowMs);
      return invalidCredentials();
    }
    this.db.run('UPDATE users SET failed_logins = 0, locked_until_ms = 0, last_login_at_ms = ? WHERE id = ?', nowMs, row.id);
    if (needsRehash(row.password_hash)) this.db.run('UPDATE users SET password_hash = ? WHERE id = ?', hashPassword(pw), row.id);
    return { ok: true, userId: row.id, displayName: row.display_name, ...this.openSession(row.id, nowMs) };
  }

  /** The account behind a session token, or undefined (unknown, revoked or expired). Renews a used token. */
  validate(token: string): AuthIdentity | undefined {
    if (token.length < 20 || token.length > 200) return undefined;
    const nowMs = this.now();
    const hash = hashToken(token);
    const row = this.db.get<{ user_id: string; expires_at_ms: number; last_seen_at_ms: number; revoked_at_ms: number | null; display_name: string; disabled_at_ms: number | null }>(
      'SELECT s.user_id, s.expires_at_ms, s.last_seen_at_ms, s.revoked_at_ms, u.display_name, u.disabled_at_ms FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?',
      hash,
    );
    if (row === undefined || row.revoked_at_ms !== null || row.disabled_at_ms !== null || row.expires_at_ms <= nowMs) return undefined;
    if (nowMs - row.last_seen_at_ms >= SLIDE_AFTER_MS) {
      this.db.run('UPDATE sessions SET last_seen_at_ms = ?, expires_at_ms = ? WHERE token_hash = ?', nowMs, nowMs + SESSION_TTL_MS, hash);
    }
    return { userId: row.user_id, displayName: row.display_name };
  }

  /** Expiry of a live token (after any renewal), for the client to show or store. */
  expiryOf(token: string): number | undefined {
    return this.db.get<{ expires_at_ms: number }>('SELECT expires_at_ms FROM sessions WHERE token_hash = ? AND revoked_at_ms IS NULL', hashToken(token))?.expires_at_ms;
  }

  /** Revokes one session; false when the token was not a live session. */
  logout(token: string): boolean {
    const result = this.db.run('UPDATE sessions SET revoked_at_ms = ? WHERE token_hash = ? AND revoked_at_ms IS NULL', this.now(), hashToken(token));
    return result.changes > 0;
  }

  /** Deletes sessions that expired or were revoked more than a day ago. */
  purge(): number {
    const cutoff = this.now() - 24 * 60 * 60 * 1000;
    return this.db.run('DELETE FROM sessions WHERE expires_at_ms <= ? OR (revoked_at_ms IS NOT NULL AND revoked_at_ms <= ?)', this.now(), cutoff).changes;
  }

  private openSession(userId: string, nowMs: number): { token: string; expiresAt: number } {
    const token = randomBytes(32).toString('base64url');
    const expiresAt = nowMs + SESSION_TTL_MS;
    this.db.run('INSERT INTO sessions (token_hash, user_id, created_at_ms, expires_at_ms, last_seen_at_ms) VALUES (?, ?, ?, ?, ?)', hashToken(token), userId, nowMs, expiresAt, nowMs);
    return { token, expiresAt };
  }

  private noteFailure(email: string, row: UserRow | undefined, nowMs: number): void {
    if (row !== undefined) {
      const fails = row.failed_logins + 1;
      const lock = fails >= ACCOUNT_LOCK_AFTER;
      this.db.run('UPDATE users SET failed_logins = ?, locked_until_ms = ? WHERE id = ?', lock ? 0 : fails, lock ? nowMs + ACCOUNT_LOCK_MS : 0, row.id);
      return;
    }
    const prior = this.unknownFailures.get(email);
    const fails = (prior?.fails ?? 0) + 1;
    const lock = fails >= ACCOUNT_LOCK_AFTER;
    this.unknownFailures.set(email, { fails: lock ? 0 : fails, lockedUntil: lock ? nowMs + ACCOUNT_LOCK_MS : 0 });
    if (this.unknownFailures.size > 5_000) this.unknownFailures.clear();
  }
}

function invalidCredentials(): AuthFailure {
  return { ok: false, code: 'INVALID_CREDENTIALS', message: 'Email or password is incorrect' };
}

function passwordProblem(password: unknown): string | undefined {
  if (typeof password !== 'string' || password.length < PASSWORD_MIN_LENGTH) return `Password: at least ${PASSWORD_MIN_LENGTH} characters`;
  if (password.length > PASSWORD_MAX_LENGTH) return `Password: at most ${PASSWORD_MAX_LENGTH} characters`;
  return undefined;
}
