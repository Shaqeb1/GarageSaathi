-- A physical return is a stock movement only, not a supplier credit, payable
-- adjustment, refund or accounting document.
CREATE TABLE purchase_receipt_returns (
  id TEXT PRIMARY KEY,
  stock_post_id TEXT NOT NULL REFERENCES purchase_receipt_stock_posts(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0),
  reason TEXT NOT NULL CHECK (length(trim(reason)) BETWEEN 1 AND 300),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE INDEX purchase_receipt_returns_post ON purchase_receipt_returns(stock_post_id, created_at, id);
CREATE TRIGGER purchase_receipt_return_guard BEFORE INSERT ON purchase_receipt_returns
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_RECEIPT_RETURN_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_receipt_stock_posts p JOIN purchase_order_receipt_lines r ON r.id = p.receipt_line_id
    JOIN purchase_order_lines l ON l.id = r.purchase_order_line_id AND l.purchase_order_id = r.purchase_order_id
    JOIN purchase_orders o ON o.id = r.purchase_order_id
    WHERE p.id = NEW.stock_post_id AND p.shop_id = NEW.shop_id AND o.shop_id = NEW.shop_id AND l.shop_id = NEW.shop_id
      AND NEW.quantity_milli <= r.quantity_milli - COALESCE((
        SELECT SUM(quantity_milli) FROM purchase_receipt_returns WHERE stock_post_id = p.id
      ), 0)
  );
END;
CREATE TRIGGER purchase_receipt_return_apply AFTER INSERT ON purchase_receipt_returns
BEGIN
  INSERT INTO inventory_movements (id, item_id, shop_id, delta_milli, reason, created_at, created_by)
  SELECT 'prr_' || NEW.id, p.item_id, NEW.shop_id, -NEW.quantity_milli,
    'Supplier return: ' || o.order_number, NEW.created_at, NEW.created_by
  FROM purchase_receipt_stock_posts p JOIN purchase_order_receipt_lines r ON r.id = p.receipt_line_id
  JOIN purchase_orders o ON o.id = r.purchase_order_id WHERE p.id = NEW.stock_post_id;
END;
CREATE TRIGGER purchase_receipt_return_no_update BEFORE UPDATE ON purchase_receipt_returns
BEGIN SELECT RAISE(ABORT, 'PURCHASE_RECEIPT_RETURN_APPEND_ONLY'); END;
CREATE TRIGGER purchase_receipt_return_no_delete BEFORE DELETE ON purchase_receipt_returns
BEGIN SELECT RAISE(ABORT, 'PURCHASE_RECEIPT_RETURN_APPEND_ONLY'); END;
