-- Owner-controlled, two-step interbranch transfers. Quantities are milli-units.
CREATE TABLE stock_transfers (
  id TEXT PRIMARY KEY,
  source_item_id TEXT NOT NULL REFERENCES inventory_items(id),
  destination_item_id TEXT NOT NULL REFERENCES inventory_items(id),
  source_shop_id TEXT NOT NULL REFERENCES shops(id),
  destination_shop_id TEXT NOT NULL REFERENCES shops(id),
  sku TEXT NOT NULL,
  item_name TEXT NOT NULL,
  brand TEXT NOT NULL,
  category TEXT NOT NULL,
  unit TEXT NOT NULL,
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 200),
  status TEXT NOT NULL CHECK (status IN ('IN_TRANSIT', 'RECEIVED', 'CANCELLED')),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  CHECK (source_shop_id != destination_shop_id)
);
CREATE INDEX stock_transfers_source ON stock_transfers(source_shop_id, created_at DESC);
CREATE INDEX stock_transfers_destination ON stock_transfers(destination_shop_id, created_at DESC);

CREATE TABLE stock_transfer_events (
  id TEXT PRIMARY KEY,
  transfer_id TEXT NOT NULL UNIQUE REFERENCES stock_transfers(id),
  action TEXT NOT NULL CHECK (action IN ('RECEIVED', 'CANCELLED')),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE TRIGGER stock_transfer_dispatch_guard BEFORE INSERT ON stock_transfers
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_BAD_INITIAL_STATE') WHERE NEW.status != 'IN_TRANSIT';
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items i JOIN shops src ON src.id = NEW.source_shop_id
      JOIN shops dst ON dst.id = NEW.destination_shop_id
    WHERE i.id = NEW.source_item_id AND i.shop_id = NEW.source_shop_id
      AND i.sku = NEW.sku AND i.name = NEW.item_name AND i.brand = NEW.brand
      AND i.category = NEW.category AND i.unit = NEW.unit
      AND src.is_active = 1 AND dst.is_active = 1 AND src.id != dst.id
      AND EXISTS (SELECT 1 FROM inventory_items target
        WHERE target.id = NEW.destination_item_id AND target.shop_id = NEW.destination_shop_id
          AND target.sku = NEW.sku AND target.name = NEW.item_name AND target.brand = NEW.brand
          AND target.category = NEW.category AND target.unit = NEW.unit)
  );
END;

CREATE TRIGGER stock_transfer_dispatch_apply AFTER INSERT ON stock_transfers
BEGIN
  INSERT INTO inventory_movements
    (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  VALUES ('strm_' || NEW.id || '_out', NEW.source_item_id, NEW.source_shop_id,
    -NEW.quantity_milli, 'Transfer dispatched: ' || NEW.id, NEW.created_at, NEW.created_by);
END;

-- The unique event is the only way to advance an in-transit transfer. Its
-- trigger credits either the destination (full receipt) or the source (cancel).
CREATE TRIGGER stock_transfer_event_guard BEFORE INSERT ON stock_transfer_events
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers WHERE id = NEW.transfer_id AND status = 'IN_TRANSIT'
  );
END;

CREATE TRIGGER stock_transfer_event_apply AFTER INSERT ON stock_transfer_events
BEGIN
  UPDATE stock_transfers SET status = NEW.action WHERE id = NEW.transfer_id;
  INSERT INTO inventory_movements
    (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'strm_' || t.id || '_in', t.destination_item_id, t.destination_shop_id, t.quantity_milli,
    'Transfer received: ' || t.id, NEW.created_at, NEW.created_by
  FROM stock_transfers t
  WHERE t.id = NEW.transfer_id AND NEW.action = 'RECEIVED';
  INSERT INTO inventory_movements
    (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'strm_' || t.id || '_cancel', t.source_item_id, t.source_shop_id, t.quantity_milli,
    'Transfer cancelled: ' || t.id, NEW.created_at, NEW.created_by
  FROM stock_transfers t WHERE t.id = NEW.transfer_id AND NEW.action = 'CANCELLED';
END;

CREATE TRIGGER stock_transfer_update_guard BEFORE UPDATE ON stock_transfers
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_IMMUTABLE') WHERE
    NEW.source_item_id != OLD.source_item_id OR NEW.destination_item_id != OLD.destination_item_id OR
    NEW.source_shop_id != OLD.source_shop_id OR
    NEW.destination_shop_id != OLD.destination_shop_id OR NEW.sku != OLD.sku OR
    NEW.item_name != OLD.item_name OR NEW.brand != OLD.brand OR NEW.category != OLD.category OR NEW.unit != OLD.unit OR
    NEW.quantity_milli != OLD.quantity_milli OR NEW.note != OLD.note OR
    NEW.created_at != OLD.created_at OR NEW.created_by != OLD.created_by OR
    OLD.status != 'IN_TRANSIT' OR NOT EXISTS (
      SELECT 1 FROM stock_transfer_events e WHERE e.transfer_id = OLD.id AND e.action = NEW.status
    );
END;
CREATE TRIGGER stock_transfer_no_delete BEFORE DELETE ON stock_transfers
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY');
END;
CREATE TRIGGER stock_transfer_event_no_update BEFORE UPDATE ON stock_transfer_events
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY');
END;
CREATE TRIGGER stock_transfer_event_no_delete BEFORE DELETE ON stock_transfer_events
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY');
END;
