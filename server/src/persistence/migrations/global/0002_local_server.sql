-- Local-server identity and archive. Until real accounts exist (users/sessions above), a seat is
-- claimed with a display name and a secret; the secret is stored only as a SHA-256 hash.

CREATE TABLE server_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
) STRICT;

CREATE TABLE local_accounts (
  season_id TEXT NOT NULL,
  participant_id TEXT NOT NULL,
  name TEXT NOT NULL COLLATE NOCASE CHECK (length(name) BETWEEN 2 AND 24),
  secret_hash TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  PRIMARY KEY (season_id, participant_id),
  UNIQUE (season_id, name)
) STRICT;

-- Final standings of a finished season, as shown in the in-game archive.
CREATE TABLE season_archive (
  season_id TEXT PRIMARY KEY,
  ended_day INTEGER NOT NULL CHECK (ended_day >= 0),
  rankings_json TEXT NOT NULL CHECK (json_valid(rankings_json)),
  secondary_json TEXT NOT NULL CHECK (json_valid(secondary_json)),
  archived_at_ms INTEGER NOT NULL CHECK (archived_at_ms >= 0)
) STRICT;
