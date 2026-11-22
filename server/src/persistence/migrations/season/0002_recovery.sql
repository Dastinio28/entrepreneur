-- Recovery bookkeeping. A snapshot records how far the command log and the journal had advanced,
-- so recovery replays exactly the commands logged after it and ignores journal rows written by a
-- discarded newer snapshot. A command row keeps its result so a retried command id is idempotent.

ALTER TABLE snapshots ADD COLUMN last_command_sequence INTEGER NOT NULL DEFAULT 0 CHECK (last_command_sequence >= 0);
ALTER TABLE snapshots ADD COLUMN journal_entries INTEGER NOT NULL DEFAULT 0 CHECK (journal_entries >= 0);
ALTER TABLE commands ADD COLUMN result_json TEXT CHECK (result_json IS NULL OR json_valid(result_json));
