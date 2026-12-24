-- The source was debited at dispatch and each receipt credited only its actual
-- quantity. Closing the remaining transit balance as shortfall makes no stock
-- movement and posts no accounting value.
CREATE TABLE stock_transfer_shortfall_closures (
  id TEXT PRIMARY KEY,
  transfer_id TEXT NOT NULL UNIQUE REFERENCES stock_transfers(id),
  expected_received_milli INTEGER NOT NULL CHECK (expected_received_milli >= 0),
  shortfall_milli INTEGER NOT NULL CHECK (shortfall_milli > 0),
  kind TEXT NOT NULL CHECK (kind IN ('MISSING', 'DAMAGED', 'OTHER')),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER stock_transfer_shortfall_guard BEFORE INSERT ON stock_transfer_shortfall_closures
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers t WHERE t.id = NEW.transfer_id AND t.status = 'IN_TRANSIT'
      AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures WHERE transfer_id = t.id)
      AND NEW.expected_received_milli = COALESCE((SELECT SUM(quantity_milli) FROM stock_transfer_receipts WHERE transfer_id = t.id), 0)
      AND NEW.shortfall_milli = t.quantity_milli - NEW.expected_received_milli
      AND NEW.shortfall_milli > 0
  );
END;
-- The legacy transfer status column cannot represent short closure; the
-- closure row is authoritative and must also guard every existing write path.
CREATE TRIGGER stock_transfer_closed_no_receipt BEFORE INSERT ON stock_transfer_receipts
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures WHERE transfer_id = NEW.transfer_id)
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_event BEFORE INSERT ON stock_transfer_events
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures WHERE transfer_id = NEW.transfer_id)
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_discrepancy BEFORE INSERT ON stock_transfer_discrepancy_notes
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures WHERE transfer_id = NEW.transfer_id)
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_status_change BEFORE UPDATE OF status ON stock_transfers
WHEN NEW.status != OLD.status AND EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures WHERE transfer_id = OLD.id)
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_shortfall_no_update BEFORE UPDATE ON stock_transfer_shortfall_closures
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_shortfall_no_delete BEFORE DELETE ON stock_transfer_shortfall_closures
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
