-- Global database: accounts, sessions, profiles, statistics, season index and archived results.
-- All tables are STRICT, so INTEGER columns reject floats and text. Timestamps are epoch
-- milliseconds supplied by the application. Money columns (suffix _cents) are integer cents.

CREATE TABLE users (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL COLLATE NOCASE UNIQUE,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 40),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  disabled_at_ms INTEGER CHECK (disabled_at_ms IS NULL OR disabled_at_ms >= 0)
) STRICT;

-- Opaque session tokens are never stored: only their SHA-256 hash.
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  expires_at_ms INTEGER NOT NULL,
  last_seen_at_ms INTEGER NOT NULL,
  revoked_at_ms INTEGER,
  CHECK (expires_at_ms > created_at_ms)
) STRICT;
CREATE INDEX idx_sessions_user ON sessions (user_id);
CREATE INDEX idx_sessions_expiry ON sessions (expires_at_ms);

CREATE TABLE player_profiles (
  user_id TEXT PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
  display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 40),
  cosmetic_ids_json TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(cosmetic_ids_json)),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= 0)
) STRICT;

CREATE TABLE player_stats (
  user_id TEXT PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
  seasons_played INTEGER NOT NULL DEFAULT 0 CHECK (seasons_played >= 0),
  seasons_won INTEGER NOT NULL DEFAULT 0 CHECK (seasons_won >= 0 AND seasons_won <= seasons_played),
  best_rank INTEGER CHECK (best_rank IS NULL OR best_rank >= 1),
  best_score INTEGER CHECK (best_score IS NULL OR best_score BETWEEN 0 AND 1000)
) STRICT;

CREATE TABLE achievements (
  user_id TEXT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  achievement_id TEXT NOT NULL,
  unlocked_at_ms INTEGER NOT NULL CHECK (unlocked_at_ms >= 0),
  season_id TEXT,
  PRIMARY KEY (user_id, achievement_id)
) STRICT;

CREATE TABLE seasons (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  preset_id TEXT NOT NULL CHECK (preset_id IN ('standard', 'blitz', 'test')),
  status TEXT NOT NULL CHECK (status IN ('scheduled', 'open', 'running', 'ended', 'archived')),
  seed TEXT NOT NULL,
  ruleset_version TEXT NOT NULL,
  end_tick INTEGER NOT NULL CHECK (end_tick > 0),
  started_at_ms INTEGER CHECK (started_at_ms IS NULL OR started_at_ms >= 0),
  ms_per_tick INTEGER NOT NULL CHECK (ms_per_tick >= 0),
  max_participants INTEGER NOT NULL DEFAULT 8 CHECK (max_participants BETWEEN 1 AND 8),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  ended_at_ms INTEGER CHECK (ended_at_ms IS NULL OR ended_at_ms >= 0),
  -- File name of the season database under var/seasons/.
  db_file TEXT NOT NULL UNIQUE
) STRICT;
CREATE INDEX idx_seasons_status ON seasons (status);

CREATE TABLE season_participants (
  season_id TEXT NOT NULL REFERENCES seasons (id) ON DELETE CASCADE,
  participant_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('human', 'ai')),
  user_id TEXT REFERENCES users (id),
  ai_profile_id TEXT CHECK (ai_profile_id IS NULL OR ai_profile_id IN
    ('growth_hacker', 'financial_manager', 'innovator', 'aggressive_competitor', 'strategic_entrepreneur')),
  display_name TEXT NOT NULL,
  person_entity_id TEXT NOT NULL,
  company_id TEXT,
  PRIMARY KEY (season_id, participant_id),
  CHECK (
    (kind = 'human' AND user_id IS NOT NULL AND ai_profile_id IS NULL) OR
    (kind = 'ai' AND user_id IS NULL AND ai_profile_id IS NOT NULL)
  )
) STRICT;
-- A user takes at most one seat per season.
CREATE UNIQUE INDEX idx_participants_user_season ON season_participants (season_id, user_id) WHERE user_id IS NOT NULL;
CREATE INDEX idx_participants_user ON season_participants (user_id) WHERE user_id IS NOT NULL;

CREATE TABLE season_results (
  season_id TEXT NOT NULL,
  participant_id TEXT NOT NULL,
  rank INTEGER NOT NULL CHECK (rank >= 1),
  score INTEGER NOT NULL CHECK (score BETWEEN 0 AND 1000),
  breakdown_json TEXT NOT NULL CHECK (json_valid(breakdown_json)),
  final_valuation_cents INTEGER NOT NULL CHECK (final_valuation_cents >= 0),
  final_cash_cents INTEGER NOT NULL,
  company_status TEXT NOT NULL CHECK (company_status IN ('active', 'insolvent', 'bankrupt', 'none')),
  archived_at_ms INTEGER NOT NULL CHECK (archived_at_ms >= 0),
  PRIMARY KEY (season_id, participant_id),
  FOREIGN KEY (season_id, participant_id) REFERENCES season_participants (season_id, participant_id),
  UNIQUE (season_id, rank)
) STRICT;
