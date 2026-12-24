-- Linked washes remain separately billed through wash receipts. They are not
-- repair invoice lines and do not imply complimentary service.
ALTER TABLE wash_orders ADD COLUMN repair_job_id TEXT REFERENCES job_cards(id);
CREATE INDEX wash_orders_repair_job ON wash_orders(repair_job_id) WHERE repair_job_id IS NOT NULL;
CREATE TRIGGER wash_repair_job_scope_guard BEFORE INSERT ON wash_orders
WHEN NEW.repair_job_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'WASH_JOB_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards j JOIN vehicles v ON v.id=j.vehicle_id
    WHERE j.id=NEW.repair_job_id AND j.shop_id=NEW.shop_id
      AND UPPER(REPLACE(COALESCE(j.registration_display_snapshot,v.registration_display),' ',''))=NEW.registration_normalized
  );
END;
CREATE TRIGGER wash_repair_job_immutable BEFORE UPDATE OF repair_job_id,shop_id,registration_normalized ON wash_orders
WHEN OLD.repair_job_id IS NOT NULL OR NEW.repair_job_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'WASH_JOB_IMMUTABLE') WHERE NEW.repair_job_id IS NOT OLD.repair_job_id
    OR NEW.shop_id != OLD.shop_id OR NEW.registration_normalized != OLD.registration_normalized;
END;
