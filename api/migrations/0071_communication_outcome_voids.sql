-- A void corrects a staff-reported entry; it says nothing about delivery.
CREATE TABLE job_communication_voids (
  id TEXT PRIMARY KEY,
  communication_id TEXT NOT NULL UNIQUE REFERENCES job_communication_outcomes(id),
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  reason TEXT NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 300),
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id),
  recorded_at TEXT NOT NULL
);
CREATE TRIGGER job_communication_void_guard BEFORE INSERT ON job_communication_voids
BEGIN
  SELECT RAISE(ABORT,'COMMUNICATION_VOID_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM job_communication_outcomes o JOIN job_cards j ON j.id=o.job_id
    WHERE o.id=NEW.communication_id AND o.job_id=NEW.job_id AND o.shop_id=NEW.shop_id AND j.shop_id=NEW.shop_id
      AND NOT EXISTS (SELECT 1 FROM job_communication_voids v WHERE v.communication_id=o.id)
  );
END;
CREATE TRIGGER job_communication_void_no_update BEFORE UPDATE ON job_communication_voids
BEGIN SELECT RAISE(ABORT,'COMMUNICATION_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER job_communication_void_no_delete BEFORE DELETE ON job_communication_voids
BEGIN SELECT RAISE(ABORT,'COMMUNICATION_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER job_communication_outcome_no_update BEFORE UPDATE ON job_communication_outcomes
BEGIN SELECT RAISE(ABORT,'COMMUNICATION_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER job_communication_outcome_no_delete BEFORE DELETE ON job_communication_outcomes
BEGIN SELECT RAISE(ABORT,'COMMUNICATION_HISTORY_APPEND_ONLY'); END;
