CREATE TABLE inventory_items (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  sku TEXT NOT NULL,
  name TEXT NOT NULL,
  brand TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL DEFAULT '',
  rack TEXT NOT NULL DEFAULT '',
  unit TEXT NOT NULL DEFAULT 'pcs',
  quantity_milli INTEGER NOT NULL DEFAULT 0 CHECK (quantity_milli >= 0),
  minimum_milli INTEGER NOT NULL DEFAULT 0 CHECK (minimum_milli >= 0),
  selling_paise INTEGER NOT NULL DEFAULT 0 CHECK (selling_paise >= 0),
  purchase_paise INTEGER CHECK (purchase_paise IS NULL OR purchase_paise >= 0),
  UNIQUE (shop_id, sku)
);
CREATE TABLE inventory_movements (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  delta_milli INTEGER NOT NULL CHECK (delta_milli != 0),
  reason TEXT NOT NULL,
  transfer_id TEXT,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX inventory_movements_item ON inventory_movements(item_id, created_at);
CREATE TRIGGER inventory_movement_guard BEFORE INSERT ON inventory_movements
BEGIN
  SELECT RAISE(ABORT, 'STOCK_INSUFFICIENT') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items WHERE id = NEW.item_id AND shop_id = NEW.shop_id
      AND quantity_milli + NEW.delta_milli >= 0
  );
END;
CREATE TRIGGER inventory_apply_movement AFTER INSERT ON inventory_movements
BEGIN
  UPDATE inventory_items SET quantity_milli = quantity_milli + NEW.delta_milli WHERE id = NEW.item_id;
END;
