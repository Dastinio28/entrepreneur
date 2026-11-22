/**
 * Password hashing with argon2id from `node:crypto` (`crypto.argon2Sync`).
 *
 * Parameters (OWASP minimum profile for argon2id): memory 19 456 KiB (19 MiB), 2 passes,
 * parallelism 1, 32-byte tag, 16-byte random salt per password. One hash takes about 30 ms on a
 * desktop CPU. The stored string is self-describing so parameters can be raised later:
 *
 *   `$argon2id$v=19$m=19456,t=2,p=1$<salt base64url>$<tag base64url>`
 *
 * Verification recomputes the tag with the stored parameters and compares in constant time.
 */
import { argon2Sync, randomBytes, timingSafeEqual } from 'node:crypto';

export const ARGON2_PARAMS = { memory: 19_456, passes: 2, parallelism: 1, tagLength: 32 } as const;
export const SALT_BYTES = 16;
export const PASSWORD_MIN_LENGTH = 10;
export const PASSWORD_MAX_LENGTH = 128;

const PREFIX = '$argon2id$v=19$';

interface Argon2Params {
  readonly memory: number;
  readonly passes: number;
  readonly parallelism: number;
  readonly tagLength: number;
}

function derive(password: string, salt: Buffer, params: Argon2Params): Buffer {
  return Buffer.from(argon2Sync('argon2id', { message: Buffer.from(password, 'utf8'), nonce: salt, ...params }));
}

export function hashPassword(password: string): string {
  const salt = randomBytes(SALT_BYTES);
  const tag = derive(password, salt, ARGON2_PARAMS);
  const { memory, passes, parallelism } = ARGON2_PARAMS;
  return `${PREFIX}m=${memory},t=${passes},p=${parallelism}$${salt.toString('base64url')}$${tag.toString('base64url')}`;
}

interface Parsed {
  readonly params: Argon2Params;
  readonly salt: Buffer;
  readonly tag: Buffer;
}

function parse(stored: string): Parsed | undefined {
  if (!stored.startsWith(PREFIX)) return undefined;
  const [paramText, saltText, tagText, extra] = stored.slice(PREFIX.length).split('$');
  if (paramText === undefined || saltText === undefined || tagText === undefined || extra !== undefined) return undefined;
  const m = /^m=(\d+),t=(\d+),p=(\d+)$/.exec(paramText);
  if (m === null) return undefined;
  const salt = Buffer.from(saltText, 'base64url');
  const tag = Buffer.from(tagText, 'base64url');
  const memory = Number(m[1]);
  const passes = Number(m[2]);
  const parallelism = Number(m[3]);
  // Bounds protect against a tampered row asking for gigabytes of memory.
  if (salt.length < 8 || tag.length < 16 || memory < 8 * parallelism || memory > 262_144 || passes < 1 || passes > 10 || parallelism < 1 || parallelism > 16) return undefined;
  return { params: { memory, passes, parallelism, tagLength: tag.length }, salt, tag };
}

/** Constant-time check of a password against a stored hash. A malformed stored value never matches. */
export function verifyPassword(password: string, stored: string): boolean {
  const parsed = parse(stored);
  if (parsed === undefined) return false;
  const candidate = derive(password, parsed.salt, parsed.params);
  return candidate.length === parsed.tag.length && timingSafeEqual(candidate, parsed.tag);
}

/** True when the stored hash uses weaker parameters than the current ones (rehash after a login). */
export function needsRehash(stored: string): boolean {
  const parsed = parse(stored);
  return parsed === undefined || parsed.params.memory < ARGON2_PARAMS.memory || parsed.params.passes < ARGON2_PARAMS.passes;
}

let dummy: string | undefined;
/**
 * Spends the time of one verification on a throw-away hash, so an unknown email takes as long as a
 * wrong password (no account-enumeration timing signal).
 */
export function burnVerification(password: string): void {
  dummy ??= hashPassword('not-a-real-password');
  verifyPassword(password, dummy);
}
