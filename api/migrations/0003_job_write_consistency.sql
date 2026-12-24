ALTER TABLE job_cards ADD COLUMN stage_revision INTEGER NOT NULL DEFAULT 0
  CHECK (stage_revision >= 0);
