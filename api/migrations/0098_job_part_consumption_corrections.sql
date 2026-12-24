-- Preserve mistaken consumption entries and restore their quantity through a
-- reasoned reversal event instead of editing history in place.
ALTER TABLE job_part_consumption_events ADD COLUMN reversal_of TEXT REFERENCES job_part_consumption_events(id);
CREATE UNIQUE INDEX job_part_consumption_reversal ON job_part_consumption_events(reversal_of) WHERE reversal_of IS NOT NULL;

DROP TRIGGER job_part_consumption_guard;
CREATE TRIGGER job_part_consumption_guard BEFORE INSERT ON job_part_consumption_events
BEGIN
  SELECT RAISE(ABORT, 'JOB_PART_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j JOIN inventory_items i ON i.id=NEW.item_id
    WHERE j.id=NEW.job_id AND j.shop_id=NEW.shop_id AND i.shop_id=NEW.shop_id
  );
  SELECT RAISE(ABORT, 'JOB_PART_CLOSED') WHERE NEW.reversal_of IS NULL AND EXISTS (
    SELECT 1 FROM job_cards WHERE id=NEW.job_id AND stage='DELIVERED_AND_CLOSED'
  );
  SELECT RAISE(ABORT, 'JOB_PART_CONSUMPTION_REVERSAL_INVALID') WHERE NEW.reversal_of IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM job_part_consumption_events original WHERE original.id=NEW.reversal_of
      AND original.reversal_of IS NULL AND original.job_id=NEW.job_id AND original.item_id=NEW.item_id
      AND original.shop_id=NEW.shop_id AND original.quantity_milli=NEW.quantity_milli
      AND length(trim(NEW.note)) > 0
  );
  SELECT RAISE(ABORT, 'JOB_PART_CONSUMED_OVER_ISSUED') WHERE NEW.reversal_of IS NULL AND NEW.quantity_milli > COALESCE((
    SELECT SUM(CASE m.action WHEN 'ISSUE' THEN m.quantity_milli ELSE -m.quantity_milli END)
      - COALESCE((SELECT SUM(CASE WHEN c.reversal_of IS NULL THEN c.quantity_milli ELSE -c.quantity_milli END)
        FROM job_part_consumption_events c WHERE c.job_id=NEW.job_id AND c.item_id=NEW.item_id), 0)
    FROM job_part_movements m WHERE m.job_id=NEW.job_id AND m.item_id=NEW.item_id
  ), 0);
END;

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
        - COALESCE((SELECT SUM(CASE WHEN c.reversal_of IS NULL THEN c.quantity_milli ELSE -c.quantity_milli END)
          FROM job_part_consumption_events c WHERE c.job_id=NEW.job_id AND c.item_id=NEW.item_id), 0)
      FROM job_part_movements WHERE job_id = NEW.job_id AND item_id = NEW.item_id
    ), 0);
END;
