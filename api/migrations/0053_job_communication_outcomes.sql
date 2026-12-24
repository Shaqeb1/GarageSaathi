-- Staff-reported events only. A prepared message or a reported attempt is not
-- evidence of delivery. No separate message-body or phone-number fields are
-- stored; free-form notes should avoid private contact details.
CREATE TABLE job_communication_outcomes (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job_cards(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  channel TEXT NOT NULL CHECK (channel IN ('PHONE', 'SMS', 'WHATSAPP', 'OTHER')),
  outcome TEXT NOT NULL CHECK (outcome IN ('ATTEMPTED', 'SENT', 'REACHED', 'NO_ANSWER', 'DECLINED', 'OTHER')),
  note TEXT NOT NULL DEFAULT '',
  recorded_by TEXT NOT NULL REFERENCES users_profiles(id),
  recorded_at TEXT NOT NULL
);
CREATE INDEX job_communication_history ON job_communication_outcomes(job_id, recorded_at DESC);
CREATE TRIGGER job_communication_scope_guard BEFORE INSERT ON job_communication_outcomes
BEGIN
  SELECT RAISE(ABORT, 'JOB_COMMUNICATION_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM job_cards WHERE id = NEW.job_id AND shop_id = NEW.shop_id
  );
END;
