-- Season database (one file per season): write-ahead command log, snapshots, the double-entry
-- journal and the projection tables. All tables are STRICT, so INTEGER columns reject floats and
-- text. Money columns (suffix _cents) are integer cents. Ticks are integer game hours.

CREATE TABLE season_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
) STRICT;

-- Person and company entities that can appear on journal lines.
CREATE TABLE entities (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('person', 'company')),
  created_tick INTEGER NOT NULL CHECK (created_tick >= 0)
) STRICT;

-- Every accepted command is appended here before it is applied (write-ahead log).
-- `sequence` is the season-wide arrival order. A command id is unique per participant.
CREATE TABLE commands (
  sequence INTEGER PRIMARY KEY CHECK (sequence >= 1),
  id TEXT NOT NULL,
  participant_id TEXT NOT NULL,
  source TEXT NOT NULL CHECK (source IN ('human', 'ai', 'system')),
  type TEXT NOT NULL,
  payload_json TEXT NOT NULL CHECK (json_valid(payload_json)),
  applied_after_tick INTEGER NOT NULL CHECK (applied_after_tick >= 0),
  status TEXT NOT NULL CHECK (status IN ('accepted', 'rejected')),
  reject_code TEXT,
  received_at_ms INTEGER NOT NULL CHECK (received_at_ms >= 0),
  UNIQUE (participant_id, id),
  CHECK ((status = 'rejected') = (reject_code IS NOT NULL))
) STRICT;
CREATE INDEX idx_commands_tick ON commands (applied_after_tick, sequence);

-- Full state snapshots, written in one transaction with the journal and projections up to `tick`.
CREATE TABLE snapshots (
  tick INTEGER PRIMARY KEY CHECK (tick >= 0),
  schema_version INTEGER NOT NULL CHECK (schema_version >= 1),
  ruleset_version TEXT NOT NULL,
  server_build TEXT NOT NULL,
  state_json TEXT NOT NULL CHECK (json_valid(state_json)),
  checksum TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0)
) STRICT;

-- The journal is append-only: rows are never updated or deleted. Corrections are REVERSAL entries.
CREATE TABLE journal_entries (
  number INTEGER PRIMARY KEY CHECK (number >= 1),
  id TEXT NOT NULL UNIQUE,
  tick INTEGER NOT NULL CHECK (tick >= 0),
  type TEXT NOT NULL,
  memo TEXT NOT NULL,
  cause_id TEXT,
  CHECK (id = 'je_' || number)
) STRICT;
CREATE INDEX idx_journal_entries_tick ON journal_entries (tick);
CREATE INDEX idx_journal_entries_type ON journal_entries (type);

CREATE TABLE journal_lines (
  entry_number INTEGER NOT NULL REFERENCES journal_entries (number),
  line_no INTEGER NOT NULL CHECK (line_no >= 0),
  entity_id TEXT NOT NULL REFERENCES entities (id),
  account_code INTEGER NOT NULL CHECK (account_code BETWEEN 1000 AND 8999),
  debit_cents INTEGER NOT NULL DEFAULT 0,
  credit_cents INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (entry_number, line_no),
  CHECK (debit_cents >= 0 AND credit_cents >= 0),
  -- Exactly one side carries an amount.
  CHECK ((debit_cents > 0 AND credit_cents = 0) OR (debit_cents = 0 AND credit_cents > 0))
) STRICT;
CREATE INDEX idx_journal_lines_entity_account ON journal_lines (entity_id, account_code);

CREATE TRIGGER trg_journal_entries_no_update BEFORE UPDATE ON journal_entries
BEGIN SELECT RAISE(ABORT, 'journal entries are immutable'); END;
CREATE TRIGGER trg_journal_entries_no_delete BEFORE DELETE ON journal_entries
BEGIN SELECT RAISE(ABORT, 'journal entries are immutable'); END;
CREATE TRIGGER trg_journal_lines_no_update BEFORE UPDATE ON journal_lines
BEGIN SELECT RAISE(ABORT, 'journal lines are immutable'); END;
CREATE TRIGGER trg_journal_lines_no_delete BEFORE DELETE ON journal_lines
BEGIN SELECT RAISE(ABORT, 'journal lines are immutable'); END;

-- Projection tables: rebuilt from state at every snapshot, used for fast reads.
CREATE TABLE companies (
  id TEXT PRIMARY KEY REFERENCES entities (id),
  name TEXT NOT NULL,
  founder_entity_id TEXT NOT NULL REFERENCES entities (id),
  industry_id TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('active', 'insolvent', 'bankrupt')),
  founded_tick INTEGER NOT NULL CHECK (founded_tick >= 0),
  shares_outstanding INTEGER NOT NULL CHECK (shares_outstanding >= 0),
  cap_table_json TEXT NOT NULL CHECK (json_valid(cap_table_json)),
  office TEXT NOT NULL DEFAULT 'home_office'
) STRICT;

CREATE TABLE products (
  id TEXT PRIMARY KEY,
  company_id TEXT NOT NULL REFERENCES companies (id),
  name TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('in_development', 'live', 'retired')),
  quality_points INTEGER NOT NULL CHECK (quality_points BETWEEN 0 AND 1000),
  development_points_milli INTEGER NOT NULL CHECK (development_points_milli >= 0),
  price_cents INTEGER NOT NULL CHECK (price_cents >= 0),
  target_segment_ids_json TEXT NOT NULL CHECK (json_valid(target_segment_ids_json)),
  launched_tick INTEGER CHECK (launched_tick IS NULL OR launched_tick >= 0)
) STRICT;
CREATE INDEX idx_products_company ON products (company_id);

CREATE TABLE employees (
  id TEXT PRIMARY KEY,
  company_id TEXT NOT NULL REFERENCES companies (id),
  role_id TEXT NOT NULL,
  name TEXT NOT NULL,
  salary_monthly_cents INTEGER NOT NULL CHECK (salary_monthly_cents >= 0),
  experience_years INTEGER NOT NULL CHECK (experience_years >= 0),
  skill INTEGER NOT NULL CHECK (skill BETWEEN 0 AND 100),
  motivation INTEGER NOT NULL CHECK (motivation BETWEEN 0 AND 100),
  hired_tick INTEGER NOT NULL CHECK (hired_tick >= 0),
  left_tick INTEGER CHECK (left_tick IS NULL OR left_tick >= hired_tick)
) STRICT;
CREATE INDEX idx_employees_company ON employees (company_id);

CREATE TABLE segment_states (
  product_id TEXT NOT NULL REFERENCES products (id),
  segment_id TEXT NOT NULL,
  active_customers INTEGER NOT NULL CHECK (active_customers >= 0),
  leads_milli INTEGER NOT NULL CHECK (leads_milli >= 0),
  mrr_cents INTEGER NOT NULL CHECK (mrr_cents >= 0),
  churn_carry_milli INTEGER NOT NULL CHECK (churn_carry_milli >= 0),
  PRIMARY KEY (product_id, segment_id)
) STRICT;

CREATE TABLE events_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  tick INTEGER NOT NULL CHECK (tick >= 0),
  kind TEXT NOT NULL,
  subject_id TEXT,
  payload_json TEXT NOT NULL CHECK (json_valid(payload_json))
) STRICT;
CREATE INDEX idx_events_log_tick ON events_log (tick);

CREATE TABLE rankings_daily (
  tick INTEGER NOT NULL CHECK (tick >= 0),
  participant_id TEXT NOT NULL,
  rank INTEGER NOT NULL CHECK (rank >= 1),
  score INTEGER NOT NULL CHECK (score BETWEEN 0 AND 1000),
  breakdown_json TEXT NOT NULL CHECK (json_valid(breakdown_json)),
  PRIMARY KEY (tick, participant_id),
  UNIQUE (tick, rank)
) STRICT;
