import { afterEach, describe, expect, it } from 'vitest';
import {
  ACCOUNT_LOCK_AFTER,
  ACCOUNT_LOCK_MS,
  AuthService,
  hashToken,
  IP_LOGIN_LIMIT,
  IP_REGISTER_LIMIT,
  normalizeEmail,
  SESSION_TTL_MS,
  SLIDE_AFTER_MS,
} from '../../server/src/auth/accounts.ts';
import { ARGON2_PARAMS, burnVerification, hashPassword, needsRehash, verifyPassword } from '../../server/src/auth/passwords.ts';
import { applyMigrations, GLOBAL_MIGRATIONS_DIR } from '../../server/src/persistence/migrate.ts';
import { openDatabase } from '../../server/src/persistence/sql-client.ts';
import type { SqlClient } from '../../server/src/persistence/sql-client.ts';

const opened: SqlClient[] = [];
afterEach(() => {
  for (const db of opened.splice(0)) db.close();
});

function setup(start = 1_700_000_000_000) {
  const db = openDatabase(':memory:');
  opened.push(db);
  applyMigrations(db, GLOBAL_MIGRATIONS_DIR, start);
  const clock = { t: start };
  const auth = new AuthService(db, () => clock.t);
  return { db, auth, clock };
}

const PW = 'correct horse battery';

describe('passwords (argon2id)', () => {
  it('hashes with a self-describing argon2id string and verifies in constant time', () => {
    const stored = hashPassword(PW);
    expect(stored).toMatch(/^\$argon2id\$v=19\$m=19456,t=2,p=1\$[A-Za-z0-9_-]+\$[A-Za-z0-9_-]+$/);
    expect(verifyPassword(PW, stored)).toBe(true);
    expect(verifyPassword(`${PW}x`, stored)).toBe(false);
    expect(verifyPassword('', stored)).toBe(false);
  });

  it('uses a fresh salt for every hash', () => {
    expect(hashPassword(PW)).not.toBe(hashPassword(PW));
  });

  it('never matches a malformed or tampered stored value', () => {
    expect(verifyPassword(PW, 'plain text')).toBe(false);
    expect(verifyPassword(PW, '$argon2id$v=19$m=999999999,t=1,p=1$AAAAAAAAAAAAAAAA$AAAAAAAAAAAAAAAAAAAAAAAA')).toBe(false);
    expect(verifyPassword(PW, '$argon2id$v=19$m=19456,t=2,p=1$AAAA$AAAA')).toBe(false);
    expect(() => burnVerification('x')).not.toThrow();
  });

  it('flags weaker stored parameters for rehash', () => {
    expect(needsRehash(hashPassword(PW))).toBe(false);
    expect(ARGON2_PARAMS.memory).toBeGreaterThanOrEqual(19_456);
    expect(needsRehash('$argon2id$v=19$m=8192,t=1,p=1$AAAAAAAAAAAAAAAA$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAA')).toBe(true);
  });
});

describe('registration', () => {
  it('creates an account and a session; the password and the token are never stored in clear', () => {
    const { auth, db } = setup();
    const r = auth.register('Ada@Example.com', PW, 'Ada', '1.1.1.1');
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    const row = db.get<{ email: string; password_hash: string }>('SELECT email, password_hash FROM users WHERE id = ?', r.userId);
    expect(row?.email).toBe('ada@example.com');
    expect(row?.password_hash.startsWith('$argon2id$')).toBe(true);
    expect(row?.password_hash).not.toContain(PW);
    const session = db.get<{ token_hash: string }>('SELECT token_hash FROM sessions WHERE user_id = ?', r.userId);
    expect(session?.token_hash).toBe(hashToken(r.token));
    expect(session?.token_hash).not.toBe(r.token);
    expect(Buffer.from(r.token, 'base64url')).toHaveLength(32);
  });

  it('validates email, password length (10) and display name', () => {
    const { auth } = setup();
    expect(auth.register('nope', PW, 'Ada', 'ip')).toMatchObject({ ok: false, code: 'INVALID_EMAIL' });
    expect(auth.register('a@b.co', 'short-pw', 'Ada', 'ip')).toMatchObject({ ok: false, code: 'INVALID_PASSWORD' });
    expect(auth.register('a@b.co', '123456789', 'Ada', 'ip')).toMatchObject({ ok: false, code: 'INVALID_PASSWORD' });
    expect(auth.register('a@b.co', '1234567890', 'A', 'ip')).toMatchObject({ ok: false, code: 'INVALID_NAME' });
    expect(auth.register('a@b.co', 'x'.repeat(129), 'Ada', 'ip')).toMatchObject({ ok: false, code: 'INVALID_PASSWORD' });
    expect(auth.register('a@b.co', '1234567890', 'Ada', 'ip').ok).toBe(true);
    expect(normalizeEmail(' Ada@Example.COM ')).toBe('ada@example.com');
    expect(normalizeEmail(42)).toBeUndefined();
  });

  it('refuses a second account with the same email, whatever its case', () => {
    const { auth } = setup();
    expect(auth.register('ada@example.com', PW, 'Ada', 'ip').ok).toBe(true);
    expect(auth.register('ADA@example.com', PW, 'Ada 2', 'ip')).toMatchObject({ ok: false, code: 'EMAIL_TAKEN' });
  });

  it('limits sign-ups per IP address', () => {
    const { auth } = setup();
    for (let i = 0; i < IP_REGISTER_LIMIT.max; i++) expect(auth.register(`user${i}@example.com`, PW, `User ${i}`, 'spam-ip').ok).toBe(true);
    const blocked = auth.register('one-more@example.com', PW, 'More', 'spam-ip');
    expect(blocked).toMatchObject({ ok: false, code: 'RATE_LIMITED' });
    expect(auth.register('other@example.com', PW, 'Other', 'calm-ip').ok).toBe(true);
  });
});

describe('login', () => {
  it('signs in with the right password, ignoring email case', () => {
    const { auth } = setup();
    auth.register('ada@example.com', PW, 'Ada', 'ip');
    const r = auth.login('ADA@example.com', PW, 'ip');
    expect(r).toMatchObject({ ok: true, displayName: 'Ada' });
  });

  it('answers a wrong password and an unknown email with the very same failure', () => {
    const { auth } = setup();
    auth.register('ada@example.com', PW, 'Ada', 'ip');
    const wrong = auth.login('ada@example.com', 'definitely wrong', 'ip');
    const unknown = auth.login('ghost@example.com', PW, 'ip');
    expect(wrong).toEqual(unknown);
    expect(wrong).toMatchObject({ ok: false, code: 'INVALID_CREDENTIALS' });
    expect(auth.login('not an email', PW, 'ip')).toEqual(wrong);
    expect(auth.login(undefined, undefined, 'ip')).toEqual(wrong);
  });

  it('locks the account after five wrong passwords, even for the right one, then unlocks', () => {
    const { auth, clock } = setup();
    auth.register('ada@example.com', PW, 'Ada', 'ip');
    for (let i = 0; i < ACCOUNT_LOCK_AFTER; i++) {
      expect(auth.login('ada@example.com', `wrong password ${i}`, `ip${i}`)).toMatchObject({ code: 'INVALID_CREDENTIALS' });
    }
    const locked = auth.login('ada@example.com', PW, 'ip-x');
    expect(locked).toMatchObject({ ok: false, code: 'TOO_MANY_ATTEMPTS' });
    clock.t += ACCOUNT_LOCK_MS + 1000;
    expect(auth.login('ada@example.com', PW, 'ip-x').ok).toBe(true);
  });

  it('locks an unknown email too, so a lock never reveals whether an account exists', () => {
    const { auth } = setup();
    for (let i = 0; i < ACCOUNT_LOCK_AFTER; i++) auth.login('ghost@example.com', 'wrong password', `ip${i}`);
    expect(auth.login('ghost@example.com', 'wrong password', 'ipz')).toMatchObject({ code: 'TOO_MANY_ATTEMPTS' });
  });

  it('a successful login resets the failure counter', () => {
    const { auth } = setup();
    auth.register('ada@example.com', PW, 'Ada', 'ip');
    for (let i = 0; i < ACCOUNT_LOCK_AFTER - 1; i++) auth.login('ada@example.com', 'wrong password', `ip${i}`);
    expect(auth.login('ada@example.com', PW, 'ip').ok).toBe(true);
    for (let i = 0; i < ACCOUNT_LOCK_AFTER - 1; i++) auth.login('ada@example.com', 'wrong password', `ip${i}`);
    expect(auth.login('ada@example.com', PW, 'ip').ok).toBe(true);
  });

  it('the lock survives a restart (the counter is stored)', () => {
    const { auth, db, clock } = setup();
    auth.register('ada@example.com', PW, 'Ada', 'ip');
    for (let i = 0; i < ACCOUNT_LOCK_AFTER; i++) auth.login('ada@example.com', 'wrong password', `ip${i}`);
    const restarted = new AuthService(db, () => clock.t);
    expect(restarted.login('ada@example.com', PW, 'ip')).toMatchObject({ code: 'TOO_MANY_ATTEMPTS' });
  });

  it('throttles one IP address across accounts', () => {
    const { auth } = setup();
    for (let i = 0; i < IP_LOGIN_LIMIT.max; i++) auth.login(`ghost${i}@example.com`, 'wrong password', 'attacker');
    expect(auth.login('ghost-next@example.com', 'wrong password', 'attacker')).toMatchObject({ ok: false, code: 'RATE_LIMITED' });
    expect(auth.login('ghost-next@example.com', 'wrong password', 'someone-else')).toMatchObject({ code: 'INVALID_CREDENTIALS' });
  });
});

describe('session tokens', () => {
  it('validates a live token and rejects forged, empty and oversized ones', () => {
    const { auth } = setup();
    const r = auth.register('ada@example.com', PW, 'Ada', 'ip');
    if (!r.ok) throw new Error('register failed');
    expect(auth.validate(r.token)).toEqual({ userId: r.userId, displayName: 'Ada' });
    expect(auth.validate('')).toBeUndefined();
    expect(auth.validate('forged-token-forged-token-forged')).toBeUndefined();
    expect(auth.validate('x'.repeat(500))).toBeUndefined();
  });

  it('expires after 30 days without use', () => {
    const { auth, clock } = setup();
    const r = auth.register('ada@example.com', PW, 'Ada', 'ip');
    if (!r.ok) throw new Error('register failed');
    expect(r.expiresAt - clock.t).toBe(SESSION_TTL_MS);
    clock.t += SESSION_TTL_MS - 1000;
    expect(auth.validate(r.token)).toBeDefined();
    clock.t += SESSION_TTL_MS - 1000; // renewed by the call above, still valid
    expect(auth.validate(r.token)).toBeDefined();
    clock.t += SESSION_TTL_MS + 1000;
    expect(auth.validate(r.token)).toBeUndefined();
  });

  it('slides the expiry only when the token is used after the slide interval', () => {
    const { auth, clock } = setup();
    const r = auth.register('ada@example.com', PW, 'Ada', 'ip');
    if (!r.ok) throw new Error('register failed');
    clock.t += SLIDE_AFTER_MS - 1;
    auth.validate(r.token);
    expect(auth.expiryOf(r.token)).toBe(r.expiresAt);
    clock.t += 2;
    auth.validate(r.token);
    expect(auth.expiryOf(r.token)).toBe(clock.t + SESSION_TTL_MS);
  });

  it('logout revokes the token, and only that one', () => {
    const { auth } = setup();
    const a = auth.register('ada@example.com', PW, 'Ada', 'ip');
    const b = auth.login('ada@example.com', PW, 'ip');
    if (!a.ok || !b.ok) throw new Error('setup failed');
    expect(auth.logout(a.token)).toBe(true);
    expect(auth.logout(a.token)).toBe(false);
    expect(auth.validate(a.token)).toBeUndefined();
    expect(auth.validate(b.token)).toBeDefined();
  });

  it('purges expired and long-revoked sessions', () => {
    const { auth, clock, db } = setup();
    const a = auth.register('ada@example.com', PW, 'Ada', 'ip');
    if (!a.ok) throw new Error('setup failed');
    expect(auth.purge()).toBe(0);
    clock.t += SESSION_TTL_MS + 1000;
    expect(auth.purge()).toBe(1);
    expect(db.get<{ n: number }>('SELECT COUNT(*) AS n FROM sessions')?.n).toBe(0);
  });
});
