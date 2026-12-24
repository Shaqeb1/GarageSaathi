CREATE TABLE tools_register (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT '',
  serial_number TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'AVAILABLE' CHECK (status IN ('AVAILABLE', 'ISSUED')),
  custodian_name TEXT,
  revision INTEGER NOT NULL DEFAULT 0 CHECK (revision >= 0),
  write_token TEXT,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX tools_register_shop_status ON tools_register(shop_id, status, name);

CREATE TABLE tool_events (
  id TEXT PRIMARY KEY,
  tool_id TEXT NOT NULL REFERENCES tools_register(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  action TEXT NOT NULL CHECK (action IN ('ISSUE', 'RETURN')),
  person_name TEXT NOT NULL,
  custodian_after TEXT,
  note TEXT NOT NULL DEFAULT '',
  revision INTEGER NOT NULL CHECK (revision > 0),
  actor_user_id TEXT NOT NULL REFERENCES users_profiles(id),
  created_at TEXT NOT NULL
);
CREATE INDEX tool_events_tool_time ON tool_events(tool_id, created_at DESC);
