CREATE TABLE job_warranty_outcome_events (
  id TEXT PRIMARY KEY,
  warranty_record_id TEXT NOT NULL REFERENCES job_warranty_records(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  visit_job_id TEXT REFERENCES job_cards(id),
  outcome TEXT NOT NULL CHECK (outcome IN ('IN_PROGRESS', 'RESOLVED', 'REFERRED', 'UNRESOLVED')),
  note TEXT NOT NULL CHECK (length(trim(note)) BETWEEN 1 AND 1000),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_warranty_outcomes_record ON job_warranty_outcome_events(warranty_record_id, created_at, id);

CREATE TRIGGER job_warranty_outcome_scope BEFORE INSERT ON job_warranty_outcome_events
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_OUTCOME_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id = w.original_job_id
    WHERE w.id = NEW.warranty_record_id AND w.shop_id = NEW.shop_id AND original.shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'WARRANTY_OUTCOME_INVALID_VISIT') WHERE NEW.visit_job_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM job_warranty_records w JOIN job_cards original ON original.id = w.original_job_id
    JOIN job_cards visit ON visit.id = NEW.visit_job_id
    WHERE w.id = NEW.warranty_record_id AND w.shop_id = NEW.shop_id
      AND visit.shop_id = NEW.shop_id AND visit.vehicle_id = original.vehicle_id
      AND visit.created_at > original.created_at
  );
END;
CREATE TRIGGER job_warranty_outcome_no_update BEFORE UPDATE ON job_warranty_outcome_events
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_OUTCOME_APPEND_ONLY');
END;
CREATE TRIGGER job_warranty_outcome_no_delete BEFORE DELETE ON job_warranty_outcome_events
BEGIN
  SELECT RAISE(ABORT, 'WARRANTY_OUTCOME_APPEND_ONLY');
END;
