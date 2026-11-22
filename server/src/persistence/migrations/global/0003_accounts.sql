-- Email accounts (round 3). `users` and `sessions` come from 0001; this adds the per-account login
-- lockout counters and the link between an account and its seat in each season.
-- Passwords are stored as argon2id strings (see server/src/auth/passwords.ts), never in clear.

ALTER TABLE users ADD COLUMN failed_logins INTEGER NOT NULL DEFAULT 0 CHECK (failed_logins >= 0);
ALTER TABLE users ADD COLUMN locked_until_ms INTEGER NOT NULL DEFAULT 0 CHECK (locked_until_ms >= 0);
ALTER TABLE users ADD COLUMN last_login_at_ms INTEGER;

-- The seat an account holds in a season. A season is a seat of its own: the same account takes a
-- new seat in the next season, and the old row keeps the season history attached to the account id.
CREATE TABLE account_seats (
  season_id TEXT NOT NULL,
  user_id TEXT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  participant_id TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  PRIMARY KEY (season_id, user_id),
  UNIQUE (season_id, participant_id)
) STRICT;
CREATE INDEX idx_account_seats_user ON account_seats (user_id);
