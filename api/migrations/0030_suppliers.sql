-- Supplier records and purchase orders are operational planning records. They
-- do not post inventory, cash, payables, or accounting entries.
CREATE TABLE suppliers (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  contact_name TEXT NOT NULL DEFAULT '' CHECK (length(contact_name) <= 100),
  phone TEXT NOT NULL DEFAULT '' CHECK (length(phone) <= 40),
  email TEXT NOT NULL DEFAULT '' CHECK (length(email) <= 160),
  notes TEXT NOT NULL DEFAULT '' CHECK (length(notes) <= 500),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  updated_at TEXT NOT NULL,
  UNIQUE (shop_id, name)
);
CREATE INDEX suppliers_shop_active ON suppliers(shop_id, is_active, name COLLATE NOCASE);

CREATE TABLE purchase_orders (
  id TEXT PRIMARY KEY,
  shop_id TEXT NOT NULL REFERENCES shops(id),
  supplier_id TEXT NOT NULL REFERENCES suppliers(id),
  order_number TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED', 'RECEIVED', 'CANCELLED')),
  notes TEXT NOT NULL DEFAULT '' CHECK (length(notes) <= 500),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  updated_at TEXT NOT NULL,
  UNIQUE (shop_id, order_number),
  UNIQUE (id, shop_id)
);
CREATE INDEX purchase_orders_shop ON purchase_orders(shop_id, created_at DESC);

CREATE TABLE purchase_order_lines (
  id TEXT PRIMARY KEY,
  purchase_order_id TEXT NOT NULL,
  shop_id TEXT NOT NULL,
  line_number INTEGER NOT NULL CHECK (line_number > 0),
  description TEXT NOT NULL CHECK (length(trim(description)) BETWEEN 1 AND 160),
  sku TEXT NOT NULL DEFAULT '' CHECK (length(sku) <= 80),
  ordered_quantity_milli INTEGER NOT NULL CHECK (ordered_quantity_milli > 0),
  received_quantity_milli INTEGER NOT NULL DEFAULT 0 CHECK (received_quantity_milli >= 0 AND received_quantity_milli <= ordered_quantity_milli),
  unit TEXT NOT NULL CHECK (length(trim(unit)) BETWEEN 1 AND 30),
  unit_cost_paise INTEGER CHECK (unit_cost_paise IS NULL OR unit_cost_paise >= 0),
  FOREIGN KEY (purchase_order_id, shop_id) REFERENCES purchase_orders(id, shop_id),
  UNIQUE (purchase_order_id, line_number)
);
CREATE INDEX purchase_order_lines_parent ON purchase_order_lines(purchase_order_id, line_number);

CREATE TABLE purchase_order_events (
  id TEXT PRIMARY KEY,
  purchase_order_id TEXT NOT NULL,
  shop_id TEXT NOT NULL,
  action TEXT NOT NULL CHECK (action IN ('CREATED', 'ORDERED', 'RECEIPT_RECORDED', 'CANCELLED')),
  note TEXT NOT NULL DEFAULT '' CHECK (length(note) <= 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id),
  FOREIGN KEY (purchase_order_id, shop_id) REFERENCES purchase_orders(id, shop_id),
  UNIQUE (purchase_order_id, id)
);
CREATE INDEX purchase_order_events_order ON purchase_order_events(purchase_order_id, created_at);

CREATE TABLE purchase_order_receipt_lines (
  id TEXT PRIMARY KEY,
  event_id TEXT NOT NULL REFERENCES purchase_order_events(id),
  purchase_order_id TEXT NOT NULL,
  purchase_order_line_id TEXT NOT NULL REFERENCES purchase_order_lines(id),
  expected_received_quantity_milli INTEGER NOT NULL CHECK (expected_received_quantity_milli >= 0),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  FOREIGN KEY (purchase_order_id, event_id) REFERENCES purchase_order_events(purchase_order_id, id),
  UNIQUE (event_id, purchase_order_line_id)
);

CREATE TRIGGER supplier_scope_guard BEFORE INSERT ON suppliers
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_BRANCH_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM shops WHERE id = NEW.shop_id AND is_active = 1
  );
END;
CREATE TRIGGER purchase_order_supplier_scope BEFORE INSERT ON purchase_orders
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_SUPPLIER_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM suppliers WHERE id = NEW.supplier_id AND shop_id = NEW.shop_id AND is_active = 1
  );
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_INITIAL_STATE') WHERE NEW.status != 'DRAFT';
END;
CREATE TRIGGER purchase_order_line_state_guard BEFORE INSERT ON purchase_order_lines
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_NOT_DRAFT') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_orders WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id AND status = 'DRAFT'
  );
END;
CREATE TRIGGER purchase_order_receipt_guard BEFORE UPDATE OF received_quantity_milli ON purchase_order_lines
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_RECEIPT_INVALID') WHERE
    NEW.received_quantity_milli <= OLD.received_quantity_milli OR
    NEW.received_quantity_milli > NEW.ordered_quantity_milli OR
    NOT EXISTS (SELECT 1 FROM purchase_orders WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id
      AND status IN ('ORDERED', 'PARTIALLY_RECEIVED'));
END;
CREATE TRIGGER purchase_order_event_guard BEFORE INSERT ON purchase_order_events
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_EVENT_SCOPE') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_orders WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id
  );
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_STALE') WHERE
    (NEW.action = 'ORDERED' AND NOT EXISTS (SELECT 1 FROM purchase_orders
      WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id AND status = 'DRAFT')) OR
    (NEW.action = 'RECEIPT_RECORDED' AND NOT EXISTS (SELECT 1 FROM purchase_orders
      WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id AND status IN ('ORDERED', 'PARTIALLY_RECEIVED')));
END;
CREATE TRIGGER purchase_order_event_apply AFTER INSERT ON purchase_order_events
WHEN NEW.action = 'ORDERED'
BEGIN
  UPDATE purchase_orders SET status = 'ORDERED', updated_at = NEW.created_at
  WHERE id = NEW.purchase_order_id AND shop_id = NEW.shop_id;
END;
CREATE TRIGGER purchase_order_receipt_line_guard BEFORE INSERT ON purchase_order_receipt_lines
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_RECEIPT_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_order_events e JOIN purchase_order_lines l ON l.id = NEW.purchase_order_line_id
      JOIN purchase_orders p ON p.id = NEW.purchase_order_id
    WHERE e.id = NEW.event_id AND e.purchase_order_id = NEW.purchase_order_id AND e.action = 'RECEIPT_RECORDED'
      AND l.purchase_order_id = NEW.purchase_order_id
      AND l.received_quantity_milli = NEW.expected_received_quantity_milli
      AND l.received_quantity_milli + NEW.quantity_milli <= l.ordered_quantity_milli
      AND p.status IN ('ORDERED', 'PARTIALLY_RECEIVED')
  );
END;
CREATE TRIGGER purchase_order_receipt_line_apply AFTER INSERT ON purchase_order_receipt_lines
BEGIN
  UPDATE purchase_order_lines SET received_quantity_milli = received_quantity_milli + NEW.quantity_milli
  WHERE id = NEW.purchase_order_line_id;
END;
CREATE TRIGGER purchase_order_receipt_line_no_update BEFORE UPDATE ON purchase_order_receipt_lines
BEGIN SELECT RAISE(ABORT, 'PURCHASE_ORDER_RECEIPT_APPEND_ONLY'); END;
CREATE TRIGGER purchase_order_receipt_line_no_delete BEFORE DELETE ON purchase_order_receipt_lines
BEGIN SELECT RAISE(ABORT, 'PURCHASE_ORDER_RECEIPT_APPEND_ONLY'); END;
CREATE TRIGGER purchase_order_event_no_update BEFORE UPDATE ON purchase_order_events
BEGIN SELECT RAISE(ABORT, 'PURCHASE_ORDER_EVENT_APPEND_ONLY'); END;
CREATE TRIGGER purchase_order_event_no_delete BEFORE DELETE ON purchase_order_events
BEGIN SELECT RAISE(ABORT, 'PURCHASE_ORDER_EVENT_APPEND_ONLY'); END;
