-- Append-only odometer observations scoped to the branch where they were recorded.
CREATE TABLE vehicle_odometer_history (
  id TEXT PRIMARY KEY,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  job_id TEXT REFERENCES job_cards(id),
  odometer_km INTEGER NOT NULL CHECK (odometer_km >= 0 AND odometer_km <= 2000000),
  source TEXT NOT NULL CHECK (source IN ('JOB_VISIT', 'MANUAL')),
  note TEXT,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id),
  UNIQUE(job_id)
);
CREATE INDEX idx_vehicle_odo_history_vehicle ON vehicle_odometer_history(vehicle_id, recorded_at DESC);
CREATE INDEX idx_vehicle_odo_history_shop ON vehicle_odometer_history(shop_id, recorded_at DESC);

CREATE TRIGGER vehicle_odometer_history_scope BEFORE INSERT ON vehicle_odometer_history
BEGIN
  SELECT RAISE(ABORT, 'ODOMETER_JOB_SCOPE') WHERE NEW.job_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM job_cards j WHERE j.id = NEW.job_id AND j.vehicle_id = NEW.vehicle_id AND j.shop_id = NEW.shop_id
      AND j.odometer_km = NEW.odometer_km
  );
  SELECT RAISE(ABORT, 'ODOMETER_MANUAL_SCOPE') WHERE NEW.job_id IS NULL AND NEW.source != 'MANUAL';
  SELECT RAISE(ABORT, 'ODOMETER_VISIT_SOURCE') WHERE NEW.job_id IS NOT NULL AND NEW.source != 'JOB_VISIT';
END;
CREATE TRIGGER vehicle_odometer_history_no_update BEFORE UPDATE ON vehicle_odometer_history
BEGIN SELECT RAISE(ABORT, 'ODOMETER_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER vehicle_odometer_history_no_delete BEFORE DELETE ON vehicle_odometer_history
BEGIN SELECT RAISE(ABORT, 'ODOMETER_HISTORY_APPEND_ONLY'); END;

-- Every new intake with a recorded reading becomes a permanent history point.
CREATE TRIGGER job_cards_record_odometer AFTER INSERT ON job_cards
WHEN NEW.odometer_km IS NOT NULL
BEGIN
  INSERT INTO vehicle_odometer_history
    (id, vehicle_id, shop_id, job_id, odometer_km, source, recorded_at, recorded_by)
  VALUES ('odo_job_' || NEW.id, NEW.vehicle_id, NEW.shop_id, NEW.id, NEW.odometer_km,
          'JOB_VISIT', NEW.created_at, NEW.created_by_user_id);
END;

-- Preserve historical visit readings already captured before this log existed.
INSERT OR IGNORE INTO vehicle_odometer_history
  (id, vehicle_id, shop_id, job_id, odometer_km, source, recorded_at, recorded_by)
SELECT 'odo_job_' || j.id, j.vehicle_id, j.shop_id, j.id, j.odometer_km, 'JOB_VISIT',
       j.created_at, j.created_by_user_id
FROM job_cards j WHERE j.odometer_km IS NOT NULL;
