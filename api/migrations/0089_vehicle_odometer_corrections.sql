-- Owner-reviewed profile odometer corrections are retained separately from
-- immutable readings captured at vehicle visits.
CREATE TABLE vehicle_odometer_corrections (
  id TEXT PRIMARY KEY,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  previous_odometer_km INTEGER CHECK (previous_odometer_km IS NULL OR previous_odometer_km BETWEEN 0 AND 2000000),
  corrected_odometer_km INTEGER CHECK (corrected_odometer_km IS NULL OR corrected_odometer_km BETWEEN 0 AND 2000000),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 5 AND 500),
  recorded_at TEXT NOT NULL,
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX idx_vehicle_odo_corrections_vehicle ON vehicle_odometer_corrections(vehicle_id, recorded_at DESC);
CREATE INDEX idx_vehicle_odo_corrections_shop ON vehicle_odometer_corrections(shop_id, recorded_at DESC);
CREATE TRIGGER vehicle_odometer_corrections_no_update BEFORE UPDATE ON vehicle_odometer_corrections
BEGIN SELECT RAISE(ABORT, 'ODOMETER_CORRECTIONS_APPEND_ONLY'); END;
CREATE TRIGGER vehicle_odometer_corrections_no_delete BEFORE DELETE ON vehicle_odometer_corrections
BEGIN SELECT RAISE(ABORT, 'ODOMETER_CORRECTIONS_APPEND_ONLY'); END;
