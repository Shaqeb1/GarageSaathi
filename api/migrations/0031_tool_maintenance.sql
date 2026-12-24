-- Append-only maintenance and loss reports. These events do not alter custody or
-- availability because a report alone cannot establish current tool condition.
CREATE TABLE tool_condition_events (
  id TEXT PRIMARY KEY,
  tool_id TEXT NOT NULL REFERENCES tools_register(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  event_type TEXT NOT NULL CHECK (event_type IN ('MAINTENANCE', 'LOSS')),
  event_date TEXT NOT NULL CHECK (length(event_date) = 10),
  note TEXT NOT NULL CHECK (length(trim(note)) > 0),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX tool_condition_events_scope_time ON tool_condition_events(shop_id, tool_id, created_at DESC);
