-- Preserve all original closure IDs and rows while allowing more than one
-- closure over time. A closure is active until its append-only reopen exists.
DROP TRIGGER stock_transfer_shortfall_guard;
DROP TRIGGER stock_transfer_closed_no_receipt;
DROP TRIGGER stock_transfer_closed_no_event;
DROP TRIGGER stock_transfer_closed_no_discrepancy;
DROP TRIGGER stock_transfer_closed_no_status_change;
DROP TRIGGER stock_transfer_shortfall_no_update;
DROP TRIGGER stock_transfer_shortfall_no_delete;
CREATE TABLE stock_transfer_shortfall_closures_new (
  id TEXT PRIMARY KEY,
  transfer_id TEXT NOT NULL REFERENCES stock_transfers(id),
  expected_received_milli INTEGER NOT NULL CHECK (expected_received_milli >= 0),
  shortfall_milli INTEGER NOT NULL CHECK (shortfall_milli > 0),
  kind TEXT NOT NULL CHECK (kind IN ('MISSING', 'DAMAGED', 'OTHER')),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
INSERT INTO stock_transfer_shortfall_closures_new SELECT * FROM stock_transfer_shortfall_closures;
DROP TABLE stock_transfer_shortfall_closures;
ALTER TABLE stock_transfer_shortfall_closures_new RENAME TO stock_transfer_shortfall_closures;
CREATE INDEX stock_transfer_shortfall_transfer ON stock_transfer_shortfall_closures(transfer_id, created_at, id);
CREATE TABLE stock_transfer_shortfall_reopens (
  id TEXT PRIMARY KEY,
  closure_id TEXT NOT NULL UNIQUE REFERENCES stock_transfer_shortfall_closures(id),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER stock_transfer_shortfall_guard BEFORE INSERT ON stock_transfer_shortfall_closures
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers t WHERE t.id = NEW.transfer_id AND t.status = 'IN_TRANSIT'
      AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures c
        WHERE c.transfer_id = t.id AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id))
      AND NEW.expected_received_milli = COALESCE((SELECT SUM(quantity_milli) FROM stock_transfer_receipts WHERE transfer_id = t.id), 0)
      AND NEW.shortfall_milli = t.quantity_milli - NEW.expected_received_milli AND NEW.shortfall_milli > 0
  );
END;
CREATE TRIGGER stock_transfer_shortfall_reopen_guard BEFORE INSERT ON stock_transfer_shortfall_reopens
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_REOPEN_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfer_shortfall_closures c JOIN stock_transfers t ON t.id = c.transfer_id
    WHERE c.id = NEW.closure_id AND t.status = 'IN_TRANSIT'
      AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id)
  );
END;
CREATE TRIGGER stock_transfer_closed_no_receipt BEFORE INSERT ON stock_transfer_receipts
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures c WHERE c.transfer_id = NEW.transfer_id
  AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id))
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_event BEFORE INSERT ON stock_transfer_events
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures c WHERE c.transfer_id = NEW.transfer_id
  AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id))
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_discrepancy BEFORE INSERT ON stock_transfer_discrepancy_notes
WHEN EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures c WHERE c.transfer_id = NEW.transfer_id
  AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id))
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_closed_no_status_change BEFORE UPDATE OF status ON stock_transfers
WHEN NEW.status != OLD.status AND EXISTS (SELECT 1 FROM stock_transfer_shortfall_closures c WHERE c.transfer_id = OLD.id
  AND NOT EXISTS (SELECT 1 FROM stock_transfer_shortfall_reopens r WHERE r.closure_id = c.id))
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT'); END;
CREATE TRIGGER stock_transfer_shortfall_no_update BEFORE UPDATE ON stock_transfer_shortfall_closures
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_shortfall_no_delete BEFORE DELETE ON stock_transfer_shortfall_closures
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_reopen_no_update BEFORE UPDATE ON stock_transfer_shortfall_reopens
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_reopen_no_delete BEFORE DELETE ON stock_transfer_shortfall_reopens
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_SHORTFALL_APPEND_ONLY'); END;
