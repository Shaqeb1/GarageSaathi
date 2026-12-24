-- Reservation events and their inventory effects are append-only. Quantities
-- are thousandths of the item's unit. RELEASE remains possible on closed jobs.
CREATE TABLE job_part_reservation_events (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  action TEXT NOT NULL CHECK (action IN ('RESERVE', 'RELEASE', 'ISSUE')),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_part_reservation_item ON job_part_reservation_events(item_id, job_id, action);
CREATE INDEX job_part_reservation_job ON job_part_reservation_events(job_id, created_at, id);

CREATE TRIGGER job_part_reservation_guard BEFORE INSERT ON job_part_reservation_events
BEGIN
  SELECT RAISE(ABORT, 'JOB_PART_RESERVATION_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j JOIN inventory_items i ON i.id = NEW.item_id
    WHERE j.id = NEW.job_id AND j.shop_id = NEW.shop_id AND i.shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'JOB_PART_CLOSED') WHERE NEW.action != 'RELEASE' AND EXISTS (
    SELECT 1 FROM job_cards WHERE id = NEW.job_id AND stage = 'DELIVERED_AND_CLOSED'
  );
  SELECT RAISE(ABORT, 'JOB_PART_RESERVATION_INSUFFICIENT') WHERE NEW.action IN ('RELEASE', 'ISSUE') AND
    NEW.quantity_milli > COALESCE((SELECT SUM(CASE action WHEN 'RESERVE' THEN quantity_milli ELSE -quantity_milli END)
      FROM job_part_reservation_events WHERE job_id = NEW.job_id AND item_id = NEW.item_id), 0);
  SELECT RAISE(ABORT, 'STOCK_INSUFFICIENT') WHERE NEW.action = 'RESERVE' AND NOT EXISTS (
    SELECT 1 FROM inventory_items i WHERE i.id = NEW.item_id AND i.shop_id = NEW.shop_id
      AND i.quantity_milli - COALESCE((SELECT SUM(CASE action WHEN 'RESERVE' THEN quantity_milli ELSE -quantity_milli END)
        FROM job_part_reservation_events WHERE item_id = i.id), 0) >= NEW.quantity_milli
  );
END;

-- ISSUE first reduces the outstanding hold, then the existing job-part trigger
-- writes the physical movement in this same statement/transaction.
CREATE TRIGGER job_part_reservation_issue AFTER INSERT ON job_part_reservation_events
WHEN NEW.action = 'ISSUE'
BEGIN
  INSERT INTO job_part_movements (id, job_id, item_id, shop_id, action, quantity_milli, created_at, created_by)
  VALUES (NEW.id, NEW.job_id, NEW.item_id, NEW.shop_id, 'ISSUE', NEW.quantity_milli, NEW.created_at, NEW.created_by);
END;
CREATE TRIGGER job_part_reservation_no_update BEFORE UPDATE ON job_part_reservation_events
BEGIN SELECT RAISE(ABORT, 'JOB_PART_RESERVATION_APPEND_ONLY'); END;
CREATE TRIGGER job_part_reservation_no_delete BEFORE DELETE ON job_part_reservation_events
BEGIN SELECT RAISE(ABORT, 'JOB_PART_RESERVATION_APPEND_ONLY'); END;

-- Require staff to resolve holds before delivery so closed jobs cannot strand
-- inventory that is needed by another job. Closed-job RELEASE remains allowed
-- as a recovery path if data was imported or a job was already closed.
CREATE TRIGGER job_delivery_reservation_guard BEFORE UPDATE OF stage ON job_cards
WHEN NEW.stage = 'DELIVERED_AND_CLOSED' AND OLD.stage != 'DELIVERED_AND_CLOSED'
BEGIN
  SELECT RAISE(ABORT, 'JOB_PART_RESERVATIONS_OPEN') WHERE EXISTS (
    SELECT 1 FROM job_part_reservation_events WHERE job_id = NEW.id GROUP BY item_id
      HAVING SUM(CASE action WHEN 'RESERVE' THEN quantity_milli ELSE -quantity_milli END) > 0
  );
END;

-- All inventory outflows, including legacy transfers, adjustments, stock counts
-- and direct job issues, must preserve stock held by any job at this branch.
DROP TRIGGER inventory_movement_guard;
CREATE TRIGGER inventory_movement_guard BEFORE INSERT ON inventory_movements
BEGIN
  SELECT RAISE(ABORT, 'STOCK_INSUFFICIENT') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items i WHERE i.id = NEW.item_id AND i.shop_id = NEW.shop_id
      AND i.quantity_milli + NEW.delta_milli >= COALESCE((
        SELECT SUM(CASE action WHEN 'RESERVE' THEN quantity_milli ELSE -quantity_milli END)
        FROM job_part_reservation_events WHERE item_id = i.id
      ), 0)
  );
END;
