-- Job linked stock movements. Quantities are thousandths of the inventory unit.
CREATE TABLE job_part_movements (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  action TEXT NOT NULL CHECK (action IN ('ISSUE', 'RETURN')),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_part_movements_job ON job_part_movements(job_id, created_at, id);
CREATE INDEX job_part_movements_item ON job_part_movements(item_id, job_id, action);

-- Keep the linkage and return limit valid even if a caller bypasses the API.
CREATE TRIGGER job_part_movement_guard BEFORE INSERT ON job_part_movements
BEGIN
  SELECT RAISE(ABORT, 'JOB_PART_CLOSED') WHERE EXISTS (
    SELECT 1 FROM job_cards WHERE id = NEW.job_id AND stage = 'DELIVERED_AND_CLOSED'
  );
  SELECT RAISE(ABORT, 'JOB_PART_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j JOIN inventory_items i ON i.id = NEW.item_id
    WHERE j.id = NEW.job_id AND j.shop_id = NEW.shop_id AND i.shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'JOB_PART_RETURN_OVER_ISSUED') WHERE NEW.action = 'RETURN' AND
    NEW.quantity_milli > COALESCE((
      SELECT SUM(CASE action WHEN 'ISSUE' THEN quantity_milli ELSE -quantity_milli END)
      FROM job_part_movements WHERE job_id = NEW.job_id AND item_id = NEW.item_id
    ), 0);
END;

-- Each movement and inventory change share one D1 batch transaction. The
-- inventory guard from 0016 rejects issues that would make stock negative.
CREATE TRIGGER job_part_apply_inventory AFTER INSERT ON job_part_movements
BEGIN
  INSERT INTO inventory_movements
    (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  VALUES (
    'jpm_' || NEW.id, NEW.item_id, NEW.shop_id,
    CASE NEW.action WHEN 'ISSUE' THEN -NEW.quantity_milli ELSE NEW.quantity_milli END,
    CASE NEW.action WHEN 'ISSUE' THEN 'Job part issue' ELSE 'Job part return' END,
    NEW.created_at, NEW.created_by
  );
END;
