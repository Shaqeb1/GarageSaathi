-- Receipt records predate stock posting. They are never posted automatically:
-- each line must be explicitly reviewed and posted once by a branch user.
CREATE TABLE purchase_receipt_stock_posts (
  id TEXT PRIMARY KEY,
  receipt_line_id TEXT NOT NULL UNIQUE REFERENCES purchase_order_receipt_lines(id),
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);

CREATE TRIGGER purchase_receipt_stock_post_guard BEFORE INSERT ON purchase_receipt_stock_posts
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_RECEIPT_STALE') WHERE EXISTS (
    SELECT 1 FROM purchase_receipt_stock_posts WHERE receipt_line_id = NEW.receipt_line_id
  ) OR NOT EXISTS (
    SELECT 1 FROM purchase_order_receipt_lines r
    JOIN purchase_order_lines l ON l.id = r.purchase_order_line_id AND l.purchase_order_id = r.purchase_order_id
    JOIN purchase_orders p ON p.id = r.purchase_order_id
    JOIN inventory_items i ON i.id = NEW.item_id
    WHERE r.id = NEW.receipt_line_id AND p.shop_id = NEW.shop_id AND l.shop_id = NEW.shop_id
      AND i.shop_id = NEW.shop_id AND length(trim(l.sku)) > 0
      AND i.sku = upper(trim(l.sku)) AND lower(trim(i.unit)) = lower(trim(l.unit))
  );
END;

CREATE TRIGGER purchase_receipt_stock_post_apply AFTER INSERT ON purchase_receipt_stock_posts
BEGIN
  INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT NEW.id, NEW.item_id, NEW.shop_id, r.quantity_milli,
    'Purchase receipt: ' || p.order_number, NEW.created_at, NEW.created_by
  FROM purchase_order_receipt_lines r JOIN purchase_orders p ON p.id = r.purchase_order_id
  WHERE r.id = NEW.receipt_line_id;
END;

CREATE TRIGGER purchase_receipt_stock_post_no_update BEFORE UPDATE ON purchase_receipt_stock_posts
BEGIN SELECT RAISE(ABORT, 'PURCHASE_RECEIPT_STOCK_APPEND_ONLY'); END;
CREATE TRIGGER purchase_receipt_stock_post_no_delete BEFORE DELETE ON purchase_receipt_stock_posts
BEGIN SELECT RAISE(ABORT, 'PURCHASE_RECEIPT_STOCK_APPEND_ONLY'); END;
