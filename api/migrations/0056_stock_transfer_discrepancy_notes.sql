-- Observations are informational only. They do not settle, reserve, write
-- off, credit, or otherwise move stock. The balance remains in transit.
CREATE TABLE stock_transfer_discrepancy_notes (
  id TEXT PRIMARY KEY,
  transfer_id TEXT NOT NULL REFERENCES stock_transfers(id),
  kind TEXT NOT NULL CHECK (kind IN ('MISSING', 'DAMAGED', 'OTHER')),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  note TEXT NOT NULL CHECK (length(trim(note)) BETWEEN 1 AND 200),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX stock_transfer_discrepancy_notes_parent ON stock_transfer_discrepancy_notes(transfer_id, created_at);
CREATE TRIGGER stock_transfer_discrepancy_note_guard BEFORE INSERT ON stock_transfer_discrepancy_notes
BEGIN
  SELECT RAISE(ABORT, 'STOCK_TRANSFER_NOT_IN_TRANSIT') WHERE NOT EXISTS (
    SELECT 1 FROM stock_transfers t WHERE t.id = NEW.transfer_id AND t.status = 'IN_TRANSIT'
      AND NEW.quantity_milli <= t.quantity_milli - COALESCE(
        (SELECT SUM(quantity_milli) FROM stock_transfer_receipts WHERE transfer_id = t.id), 0)
  );
END;
CREATE TRIGGER stock_transfer_discrepancy_note_no_update BEFORE UPDATE ON stock_transfer_discrepancy_notes
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY'); END;
CREATE TRIGGER stock_transfer_discrepancy_note_no_delete BEFORE DELETE ON stock_transfer_discrepancy_notes
BEGIN SELECT RAISE(ABORT, 'STOCK_TRANSFER_APPEND_ONLY'); END;
