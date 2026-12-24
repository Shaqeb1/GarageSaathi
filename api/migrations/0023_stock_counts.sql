-- Append-only, optimistic stock count snapshots. All quantities are integer milli-units.
CREATE TABLE inventory_stock_counts (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  expected_quantity_milli INTEGER NOT NULL CHECK (expected_quantity_milli >= 0),
  expected_movement_revision INTEGER NOT NULL CHECK (expected_movement_revision >= 0),
  counted_quantity_milli INTEGER NOT NULL CHECK (counted_quantity_milli >= 0),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX inventory_stock_counts_item ON inventory_stock_counts(item_id, created_at DESC);

CREATE TRIGGER inventory_stock_count_guard BEFORE INSERT ON inventory_stock_counts
BEGIN
  SELECT RAISE(ABORT, 'STOCK_COUNT_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items WHERE id = NEW.item_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'STOCK_COUNT_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items WHERE id = NEW.item_id AND shop_id = NEW.shop_id
      AND quantity_milli = NEW.expected_quantity_milli
  );
  SELECT RAISE(ABORT, 'STOCK_COUNT_STALE') WHERE
    (SELECT COUNT(*) FROM inventory_movements WHERE item_id = NEW.item_id) != NEW.expected_movement_revision;
END;

-- Adjust through the existing inventory ledger so its non-negative guard and
-- inventory quantity trigger remain the single source of truth. Equal counts
-- still create the snapshot but do not create a zero-delta movement.
CREATE TRIGGER inventory_stock_count_apply AFTER INSERT ON inventory_stock_counts
WHEN NEW.counted_quantity_milli != NEW.expected_quantity_milli
BEGIN
  INSERT INTO inventory_movements
    (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  VALUES (
    'scm_' || NEW.id, NEW.item_id, NEW.shop_id,
    NEW.counted_quantity_milli - NEW.expected_quantity_milli,
    'Stock count: ' || NEW.reason, NEW.created_at, NEW.created_by
  );
END;

CREATE TRIGGER inventory_stock_count_no_update BEFORE UPDATE ON inventory_stock_counts
BEGIN
  SELECT RAISE(ABORT, 'STOCK_COUNT_APPEND_ONLY');
END;
CREATE TRIGGER inventory_stock_count_no_delete BEFORE DELETE ON inventory_stock_counts
BEGIN
  SELECT RAISE(ABORT, 'STOCK_COUNT_APPEND_ONLY');
END;

-- The movement count is the optimistic revision token, so ledger rows must
-- remain append-only for that token to detect every intervening movement.
CREATE TRIGGER inventory_movement_no_update BEFORE UPDATE ON inventory_movements
BEGIN
  SELECT RAISE(ABORT, 'INVENTORY_MOVEMENTS_APPEND_ONLY');
END;
CREATE TRIGGER inventory_movement_no_delete BEFORE DELETE ON inventory_movements
BEGIN
  SELECT RAISE(ABORT, 'INVENTORY_MOVEMENTS_APPEND_ONLY');
END;
