-- Owner-recorded observations only: no accounting, coverage or inventory posting.
CREATE TABLE job_warranty_cost_notes (
  id TEXT PRIMARY KEY,
  warranty_record_id TEXT NOT NULL REFERENCES job_warranty_records(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  visit_job_id TEXT REFERENCES job_cards(id),
  action TEXT NOT NULL CHECK (action IN ('RECORD','VOID')),
  reverses_id TEXT UNIQUE REFERENCES job_warranty_cost_notes(id),
  category TEXT NOT NULL CHECK (category IN ('PARTS','LABOUR','OUTSIDE','OTHER')),
  amount_paise INTEGER NOT NULL CHECK (amount_paise > 0 AND amount_paise <= 100000000),
  note TEXT NOT NULL CHECK (length(trim(note)) BETWEEN 1 AND 500),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  CHECK ((action='RECORD' AND reverses_id IS NULL) OR (action='VOID' AND reverses_id IS NOT NULL))
);
CREATE INDEX warranty_cost_notes_record ON job_warranty_cost_notes(warranty_record_id, created_at, id);
CREATE TRIGGER warranty_cost_notes_guard BEFORE INSERT ON job_warranty_cost_notes
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_COST_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id=w.original_job_id
    WHERE w.id=NEW.warranty_record_id AND w.shop_id=NEW.shop_id AND original.shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT, 'WARRANTY_COST_VISIT') WHERE NEW.visit_job_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id=w.original_job_id
    JOIN job_cards visit ON visit.id=NEW.visit_job_id
    WHERE w.id=NEW.warranty_record_id AND visit.shop_id=NEW.shop_id
      AND visit.vehicle_id=original.vehicle_id AND visit.created_at>original.created_at
  );
  SELECT RAISE(ABORT, 'WARRANTY_COST_VOID') WHERE NEW.action='VOID' AND NOT EXISTS (
    SELECT 1 FROM job_warranty_cost_notes prior WHERE prior.id=NEW.reverses_id AND prior.action='RECORD'
      AND prior.warranty_record_id=NEW.warranty_record_id AND prior.shop_id=NEW.shop_id
      AND prior.amount_paise=NEW.amount_paise AND prior.category=NEW.category
      AND prior.visit_job_id IS NEW.visit_job_id
      AND NOT EXISTS (SELECT 1 FROM job_warranty_cost_notes v WHERE v.reverses_id=prior.id)
  );
END;
CREATE TRIGGER warranty_cost_notes_no_update BEFORE UPDATE ON job_warranty_cost_notes
BEGIN SELECT RAISE(ABORT, 'WARRANTY_COST_APPEND_ONLY'); END;
CREATE TRIGGER warranty_cost_notes_no_delete BEFORE DELETE ON job_warranty_cost_notes
BEGIN SELECT RAISE(ABORT, 'WARRANTY_COST_APPEND_ONLY'); END;
