-- Append-only warranty notes linked to the originating job card.
CREATE TABLE job_warranty_records (
  id TEXT PRIMARY KEY,
  original_job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  note TEXT NOT NULL CHECK (length(trim(note)) BETWEEN 1 AND 500),
  coverage TEXT NOT NULL CHECK (length(trim(coverage)) BETWEEN 1 AND 300),
  reference TEXT NOT NULL DEFAULT '' CHECK (length(reference) <= 120),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_warranty_records_job ON job_warranty_records(original_job_id, created_at, id);

CREATE TRIGGER job_warranty_scope BEFORE INSERT ON job_warranty_records
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_JOB_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards WHERE id = NEW.original_job_id AND shop_id = NEW.shop_id
  );
END;
CREATE TRIGGER job_warranty_no_update BEFORE UPDATE ON job_warranty_records
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_APPEND_ONLY');
END;
CREATE TRIGGER job_warranty_no_delete BEFORE DELETE ON job_warranty_records
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_APPEND_ONLY');
END;
