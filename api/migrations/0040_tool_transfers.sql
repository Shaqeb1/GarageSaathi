CREATE TABLE tool_transfer_events (
  id TEXT PRIMARY KEY,
  tool_id TEXT NOT NULL REFERENCES tools_register(id),
  from_shop_id TEXT NOT NULL REFERENCES shops(id),
  to_shop_id TEXT NOT NULL REFERENCES shops(id),
  person_name TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  revision INTEGER NOT NULL CHECK (revision > 0),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL,
  CHECK (from_shop_id != to_shop_id)
);
CREATE INDEX tool_transfer_history ON tool_transfer_events(tool_id, created_at DESC);
