-- Unlinking corrects the current fleet association; it does not assign past jobs
-- or financial responsibility to a fleet. The old link snapshot is retained.
CREATE TABLE fleet_vehicle_unlink_events (
  id TEXT PRIMARY KEY,
  link_id TEXT NOT NULL UNIQUE,
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id),
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  registration_snapshot TEXT NOT NULL,
  make_model_snapshot TEXT NOT NULL,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  linked_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  linked_at TEXT NOT NULL,
  reason TEXT NOT NULL CHECK(length(trim(reason)) BETWEEN 1 AND 300),
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX fleet_vehicle_unlink_history ON fleet_vehicle_unlink_events(fleet_account_id,created_at,id);
CREATE TRIGGER fleet_vehicle_unlink_guard BEFORE INSERT ON fleet_vehicle_unlink_events
BEGIN
  SELECT RAISE(ABORT,'FLEET_VEHICLE_UNLINK_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM fleet_account_vehicles l JOIN vehicles v ON v.id=l.vehicle_id
    WHERE l.id=NEW.link_id AND l.fleet_account_id=NEW.fleet_account_id AND l.vehicle_id=NEW.vehicle_id
      AND l.shop_id=NEW.shop_id AND l.linked_at=NEW.linked_at AND l.linked_by_user_id=NEW.linked_by_user_id
      AND v.registration_display=NEW.registration_snapshot AND v.make_model=NEW.make_model_snapshot
  );
END;
CREATE TRIGGER fleet_vehicle_unlink_apply AFTER INSERT ON fleet_vehicle_unlink_events
BEGIN DELETE FROM fleet_account_vehicles WHERE id=NEW.link_id; END;
CREATE TRIGGER fleet_vehicle_link_no_update BEFORE UPDATE ON fleet_account_vehicles
BEGIN SELECT RAISE(ABORT,'FLEET_VEHICLE_LINK_IMMUTABLE'); END;
CREATE TRIGGER fleet_vehicle_link_guard_delete BEFORE DELETE ON fleet_account_vehicles
WHEN NOT EXISTS (SELECT 1 FROM fleet_vehicle_unlink_events e WHERE e.link_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'FLEET_VEHICLE_UNLINK_EVENT_REQUIRED'); END;
CREATE TRIGGER fleet_vehicle_unlink_no_update BEFORE UPDATE ON fleet_vehicle_unlink_events
BEGIN SELECT RAISE(ABORT,'FLEET_VEHICLE_HISTORY_APPEND_ONLY'); END;
CREATE TRIGGER fleet_vehicle_unlink_no_delete BEFORE DELETE ON fleet_vehicle_unlink_events
BEGIN SELECT RAISE(ABORT,'FLEET_VEHICLE_HISTORY_APPEND_ONLY'); END;
