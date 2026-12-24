ALTER TABLE vehicles ADD COLUMN ownership_revision INTEGER NOT NULL DEFAULT 0 CHECK (ownership_revision >= 0);
ALTER TABLE vehicles ADD COLUMN ownership_write_token TEXT;

CREATE TABLE vehicle_ownership_events (
  id TEXT PRIMARY KEY,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  revision INTEGER NOT NULL CHECK (revision > 0),
  previous_customer_id TEXT NOT NULL REFERENCES customers(id),
  next_customer_id TEXT NOT NULL REFERENCES customers(id),
  effective_date TEXT NOT NULL CHECK (length(effective_date) = 10),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  UNIQUE(vehicle_id, revision)
);
CREATE INDEX vehicle_ownership_events_vehicle ON vehicle_ownership_events(vehicle_id, revision DESC);

CREATE TRIGGER vehicle_ownership_event_guard BEFORE INSERT ON vehicle_ownership_events
BEGIN
  SELECT RAISE(ABORT, 'VEHICLE_OWNERSHIP_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM vehicles v JOIN job_cards j ON j.vehicle_id=v.id
    WHERE v.id=NEW.vehicle_id AND v.customer_id=NEW.previous_customer_id
      AND v.ownership_revision=NEW.revision-1 AND j.shop_id=NEW.shop_id
  );
END;
CREATE TRIGGER vehicle_ownership_event_apply AFTER INSERT ON vehicle_ownership_events
BEGIN
  UPDATE vehicles SET customer_id=NEW.next_customer_id,
    ownership_revision=NEW.revision, ownership_write_token=NEW.id
  WHERE id=NEW.vehicle_id AND customer_id=NEW.previous_customer_id
    AND ownership_revision=NEW.revision-1;
END;
CREATE TRIGGER vehicle_ownership_events_no_update BEFORE UPDATE ON vehicle_ownership_events
BEGIN SELECT RAISE(ABORT, 'VEHICLE_OWNERSHIP_APPEND_ONLY'); END;
CREATE TRIGGER vehicle_ownership_events_no_delete BEFORE DELETE ON vehicle_ownership_events
BEGIN SELECT RAISE(ABORT, 'VEHICLE_OWNERSHIP_APPEND_ONLY'); END;
