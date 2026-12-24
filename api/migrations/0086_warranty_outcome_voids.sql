-- Correct a staff-entered note without altering or deleting its history.
CREATE TABLE job_warranty_outcome_voids (
  id TEXT PRIMARY KEY,
  outcome_id TEXT NOT NULL UNIQUE REFERENCES job_warranty_outcome_events(id),
  warranty_record_id TEXT NOT NULL REFERENCES job_warranty_records(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  reason TEXT NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 500),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER warranty_outcome_void_guard BEFORE INSERT ON job_warranty_outcome_voids
BEGIN
  SELECT RAISE(ABORT,'WARRANTY_OUTCOME_VOID_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM job_warranty_outcome_events o JOIN job_warranty_records w ON w.id=o.warranty_record_id
    WHERE o.id=NEW.outcome_id AND o.warranty_record_id=NEW.warranty_record_id AND o.shop_id=NEW.shop_id AND w.shop_id=NEW.shop_id
      AND NOT EXISTS (SELECT 1 FROM job_warranty_outcome_voids v WHERE v.outcome_id=o.id)
  );
END;
CREATE TRIGGER warranty_outcome_void_no_update BEFORE UPDATE ON job_warranty_outcome_voids
BEGIN SELECT RAISE(ABORT,'WARRANTY_OUTCOME_VOID_APPEND_ONLY'); END;
CREATE TRIGGER warranty_outcome_void_no_delete BEFORE DELETE ON job_warranty_outcome_voids
BEGIN SELECT RAISE(ABORT,'WARRANTY_OUTCOME_VOID_APPEND_ONLY'); END;
