/**
 * Seats and session tokens. Two ways to hold a seat:
 * - Email accounts (`auth/accounts.ts`): a bearer token is validated against the global database
 *   and mapped to the account's seat in the current season (`account_seats`). Seats are claimed
 *   lazily, so a token that survives a season roll gets a seat in the new season.
 * - Legacy local login (`login(name, secret)`, dev flag `ENTREPRENEUR_LEGACY_LOGIN`): a name owns one
 *   seat for the whole season, protected by its secret (SHA-256 hash). Tokens are random, held in
 *   memory only, and a new login invalidates the previous token of the same seat.
 * All seat-claiming rules live in `claimSeat`, the single place to adapt when seat allocation changes.
 */
import { randomBytes } from 'node:crypto';
import type { AuthService } from '../auth/accounts.ts';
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
  private readonly auth: AuthService | undefined;

  constructor(runtime: () => SeasonRuntime, now: () => number = Date.now, auth?: AuthService) {
    this.runtime = runtime;
    this.now = now;
    this.auth = auth;
  }

  /** The seat behind a bearer token: a legacy token, or a valid account session. */
  participantOf(token: string): string | undefined {
    const legacy = this.tokens.get(token);
    if (legacy !== undefined) return legacy;
    const identity = this.auth?.validate(token);
    if (identity === undefined) return undefined;
    return this.seatOfAccount(identity.userId, identity.displayName);
  }

  /**
   * The seat an account holds in the current season, claiming a free human seat on first use.
   * Undefined when the account has no seat and none is free.
   */
  seatOfAccount(userId: string, displayName: string): string | undefined {
    const runtime = this.runtime();
    const seasonId = runtime.season.seasonId;
    const existing = runtime.global.db.get<{ participant_id: string }>('SELECT participant_id FROM account_seats WHERE season_id = ? AND user_id = ?', seasonId, userId);
    let participantId = existing?.participant_id;
    if (participantId === undefined) {
      const seat = this.claimSeat();
      if (seat === undefined) return undefined;
      participantId = seat;
      const taken = new Set(runtime.accountList().map((a) => a.name.toLowerCase()));
      let name = displayName;
      for (let n = 2; taken.has(name.toLowerCase()); n++) name = `${displayName.slice(0, 20)} ${n}`;
      runtime.global.db.transaction(() => {
        runtime.addAccount({ participantId: seat, name, secretHash: `account:${userId}` });
        runtime.global.db.run('INSERT INTO account_seats (season_id, user_id, participant_id, created_at_ms) VALUES (?, ?, ?, ?)', seasonId, userId, seat, this.now());
      });
    }
    const participant = runtime.season.participants.find((p) => p.id === participantId);
    if (participant === undefined) return undefined;
    // Season history follows the account id (read by view.ts through the participant record).
    participant.accountId = userId;
    participant.connected = true;
    return participantId;
  }

  /** The first human seat nobody holds, or undefined when the season is full. */
  private claimSeat(): string | undefined {
    const runtime = this.runtime();
    const taken = new Set(runtime.accountList().map((x) => x.participantId));
    return runtime.season.participants.find((p) => p.kind === 'human' && !taken.has(p.id))?.id;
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
      const seat = this.claimSeat();
      if (seat === undefined) return { ok: false, code: 'SEASON_FULL', message: 'This season is full: registration has closed and AI companies took the open seats. You can join the next season.' };
      account = { participantId: seat, name: clean, secretHash: hashSecret(secret) };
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
