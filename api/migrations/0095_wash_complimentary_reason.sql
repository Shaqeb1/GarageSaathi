ALTER TABLE wash_orders ADD COLUMN billing_choice TEXT NOT NULL DEFAULT 'SEPARATE'
  CHECK (billing_choice IN ('SEPARATE','COMPLIMENTARY'));
ALTER TABLE wash_orders ADD COLUMN complimentary_reason TEXT;
CREATE TRIGGER wash_complimentary_guard_insert BEFORE INSERT ON wash_orders
BEGIN
  SELECT RAISE(ABORT, 'WASH_BILLING_CHOICE_INVALID') WHERE
    (NEW.billing_choice='COMPLIMENTARY' AND (NEW.amount_paise != 0 OR length(trim(COALESCE(NEW.complimentary_reason,'')))=0)) OR
    (NEW.billing_choice='SEPARATE' AND NEW.complimentary_reason IS NOT NULL);
END;
CREATE TRIGGER wash_complimentary_guard_update BEFORE UPDATE OF billing_choice, complimentary_reason, amount_paise ON wash_orders
BEGIN
  SELECT RAISE(ABORT, 'WASH_BILLING_CHOICE_INVALID') WHERE
    (NEW.billing_choice='COMPLIMENTARY' AND (NEW.amount_paise != 0 OR length(trim(COALESCE(NEW.complimentary_reason,'')))=0)) OR
    (NEW.billing_choice='SEPARATE' AND NEW.complimentary_reason IS NOT NULL);
END;
