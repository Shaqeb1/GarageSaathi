CREATE TABLE IF NOT EXISTS fleet_accounts (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  name TEXT NOT NULL COLLATE NOCASE,
  contact_name TEXT NOT NULL,
  phone TEXT,
  created_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  UNIQUE (shop_id, name)
);
CREATE INDEX IF NOT EXISTS idx_fleet_accounts_shop_name ON fleet_accounts(shop_id, name);

CREATE TABLE IF NOT EXISTS fleet_account_vehicles (
  id TEXT PRIMARY KEY,
  fleet_account_id TEXT NOT NULL REFERENCES fleet_accounts(id) ON DELETE CASCADE,
  vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  linked_by_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  linked_at TEXT NOT NULL,
  UNIQUE (fleet_account_id, vehicle_id),
  UNIQUE (shop_id, vehicle_id)
);
CREATE INDEX IF NOT EXISTS idx_fleet_account_vehicles_fleet ON fleet_account_vehicles(fleet_account_id);

CREATE TRIGGER fleet_vehicle_scope_guard BEFORE INSERT ON fleet_account_vehicles
BEGIN
  SELECT RAISE(ABORT, 'FLEET_SCOPE_MISMATCH') WHERE NOT EXISTS (
    SELECT 1 FROM fleet_accounts f WHERE f.id=NEW.fleet_account_id AND f.shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT, 'FLEET_VEHICLE_BRANCH_REQUIRED') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j WHERE j.vehicle_id=NEW.vehicle_id AND j.shop_id=NEW.shop_id
  );
END;
