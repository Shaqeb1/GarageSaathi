-- Each receipt credits the destination exactly once. An incomplete transfer
-- stays in transit until its full quantity has been received.
CREATE TABLE stock_transfer_receipts (
  id TEXT PRIMARY KEY,
  transfer_id TEXT NOT NULL REFERENCES stock_transfers(id),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 200),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX stock_transfer_receipts_parent ON stock_transfer_receipts(transfer_id, created_at);

DROP TRIGGER stock_transfer_event_guard;
DROP TRIGGER stock_transfer_event_apply;

CREATE TRIGGER stock_transfer_event_guard BEFORE INSERT ON stock_transfer_events
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers WHERE id = NEW.transfer_id AND status = 'IN_TRANSIT'
  );
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT') WHERE
    (NEW.action = 'CANCELLED' AND EXISTS (SELECT 1 FROM stock_transfer_receipts WHERE transfer_id = NEW.transfer_id)) OR
    (NEW.action = 'RECEIVED' AND EXISTS (SELECT 1 FROM stock_transfer_receipts WHERE transfer_id = NEW.transfer_id)
      AND (SELECT COALESCE(SUM(quantity_milli), 0) FROM stock_transfer_receipts WHERE transfer_id = NEW.transfer_id)
        != (SELECT quantity_milli FROM stock_transfers WHERE id = NEW.transfer_id));
END;

CREATE TRIGGER stock_transfer_event_apply AFTER INSERT ON stock_transfer_events
BEGIN
  UPDATE stock_transfers SET status = NEW.action WHERE id = NEW.transfer_id;
  INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'strm_' || t.id || '_in', t.destination_item_id, t.destination_shop_id, t.quantity_milli,
    'Transfer received: ' || t.id, NEW.created_at, NEW.created_by
  FROM stock_transfers t WHERE t.id = NEW.transfer_id AND NEW.action = 'RECEIVED'
    AND NOT EXISTS (SELECT 1 FROM stock_transfer_receipts WHERE transfer_id = t.id);
  INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'strm_' || t.id || '_cancel', t.source_item_id, t.source_shop_id, t.quantity_milli,
    'Transfer cancelled: ' || t.id, NEW.created_at, NEW.created_by
  FROM stock_transfers t WHERE t.id = NEW.transfer_id AND NEW.action = 'CANCELLED';
END;

CREATE TRIGGER stock_transfer_receipt_guard BEFORE INSERT ON stock_transfer_receipts
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers t WHERE t.id = NEW.transfer_id AND t.status = 'IN_TRANSIT'
      AND NEW.quantity_milli <= t.quantity_milli - COALESCE(
        (SELECT SUM(quantity_milli) FROM stock_transfer_receipts WHERE transfer_id = t.id), 0)
  );
END;

CREATE TRIGGER stock_transfer_receipt_apply AFTER INSERT ON stock_transfer_receipts
BEGIN
  INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'strmr_' || NEW.id, destination_item_id, destination_shop_id, NEW.quantity_milli,
    'Transfer receipt: ' || id, NEW.created_at, NEW.created_by
  FROM stock_transfers WHERE id = NEW.transfer_id;
  INSERT INTO stock_transfer_events (id, transfer_id, action, created_at, created_by)
  SELECT 'strme_' || NEW.id, id, 'RECEIVED', NEW.created_at, NEW.created_by
  FROM stock_transfers WHERE id = NEW.transfer_id AND quantity_milli =
    (SELECT COALESCE(SUM(quantity_milli), 0) FROM stock_transfer_receipts WHERE transfer_id = NEW.transfer_id);
END;

CREATE TRIGGER stock_transfer_receipt_no_update BEFORE UPDATE ON stock_transfer_receipts
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_receipt_no_delete BEFORE DELETE ON stock_transfer_receipts
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY'); END;
