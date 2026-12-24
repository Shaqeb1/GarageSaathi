-- A hold is an explicit operational decision, separate from a condition report.
-- Custody remains intact so an issued tool can still be returned while on hold.
ALTER TABLE tools_register ADD COLUMN availability_hold INTEGER NOT NULL DEFAULT 0 CHECK (availability_hold IN (0, 1));

CREATE TABLE tool_availability_events (
  id TEXT PRIMARY KEY,
  tool_id TEXT NOT NULL REFERENCES tools_register(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  action TEXT NOT NULL CHECK (action IN ('HOLD', 'RELEASE')),
  reason TEXT NOT NULL CHECK (length(trim(reason)) > 0),
  revision INTEGER NOT NULL CHECK (revision > 0),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX tool_availability_events_history ON tool_availability_events(tool_id, revision DESC);
