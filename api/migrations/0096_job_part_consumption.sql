-- Technician-reported consumption is a separate, append-only quantity record.
-- It does not post inventory movements or billing entries.
CREATE TABLE job_part_consumption_events (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX job_part_consumption_job ON job_part_consumption_events(job_id, created_at, id);
CREATE INDEX job_part_consumption_item ON job_part_consumption_events(item_id, job_id);

CREATE TRIGGER job_part_consumption_guard BEFORE INSERT ON job_part_consumption_events
BEGIN
  SELECT RAISE(ABORT, 'JOB_PART_CLOSED') WHERE EXISTS (
    SELECT 1 FROM job_cards WHERE id=NEW.job_id AND stage='DELIVERED_AND_CLOSED'
  );
  SELECT RAISE(ABORT, 'JOB_PART_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j JOIN inventory_items i ON i.id=NEW.item_id
    WHERE j.id=NEW.job_id AND j.shop_id=NEW.shop_id AND i.shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT, 'JOB_PART_CONSUMED_OVER_ISSUED') WHERE NEW.quantity_milli > COALESCE((
    SELECT SUM(CASE m.action WHEN 'ISSUE' THEN m.quantity_milli ELSE -m.quantity_milli END)
      - COALESCE((SELECT SUM(c.quantity_milli) FROM job_part_consumption_events c
        WHERE c.job_id=NEW.job_id AND c.item_id=NEW.item_id), 0)
    FROM job_part_movements m WHERE m.job_id=NEW.job_id AND m.item_id=NEW.item_id
  ), 0);
END;

CREATE TRIGGER job_part_consumption_no_update BEFORE UPDATE ON job_part_consumption_events
BEGIN SELECT RAISE(ABORT, 'JOB_PART_CONSUMPTION_APPEND_ONLY'); END;
CREATE TRIGGER job_part_consumption_no_delete BEFORE DELETE ON job_part_consumption_events
BEGIN SELECT RAISE(ABORT, 'JOB_PART_CONSUMPTION_APPEND_ONLY'); END;

-- A return represents unused stock physically returned to inventory. It cannot
-- exceed what remains at the job after reported consumption.
DROP TRIGGER job_part_movement_guard;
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
        - COALESCE((SELECT SUM(c.quantity_milli) FROM job_part_consumption_events c
          WHERE c.job_id=NEW.job_id AND c.item_id=NEW.item_id), 0)
      FROM job_part_movements WHERE job_id = NEW.job_id AND item_id = NEW.item_id
    ), 0);
END;
