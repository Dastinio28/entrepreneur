-- Block and mute lists (round 4, MULTIPLAYER 14). One row per (season, owner seat, target seat, kind):
-- a block hides chat and emotes both ways and refuses social commands from the blocked founder;
-- a mute only hides their chat. Kept in the global database so they survive restarts.
CREATE TABLE social_lists (
  season_id TEXT NOT NULL,
  owner_id TEXT NOT NULL,
  target_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('block', 'mute')),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0),
  PRIMARY KEY (season_id, owner_id, target_id, kind)
) STRICT;
