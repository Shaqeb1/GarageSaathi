CREATE TABLE low_stock_reorder_drafts (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL REFERENCES inventory_items(id),
  order_id TEXT NOT NULL UNIQUE REFERENCES purchase_orders(id),
  shop_id TEXT NOT NULL REFERENCES shops(id),
  expected_quantity_milli INTEGER NOT NULL,
  expected_minimum_milli INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL REFERENCES users_profiles(id)
);
CREATE TRIGGER low_stock_reorder_guard BEFORE INSERT ON low_stock_reorder_drafts
BEGIN
  SELECT RAISE(ABORT, 'PURCHASE_ORDER_STALE') WHERE NOT EXISTS (
    SELECT 1 FROM inventory_items i JOIN purchase_orders p ON p.id = NEW.order_id
    JOIN purchase_order_lines l ON l.purchase_order_id = p.id
    WHERE i.id = NEW.item_id AND i.shop_id = NEW.shop_id AND p.shop_id = NEW.shop_id AND p.status = 'DRAFT'
      AND i.quantity_milli = NEW.expected_quantity_milli AND i.minimum_milli = NEW.expected_minimum_milli
      AND i.quantity_milli < i.minimum_milli AND l.shop_id = i.shop_id
      AND upper(trim(l.sku)) = i.sku AND lower(trim(l.unit)) = lower(trim(i.unit))
  ) OR EXISTS (
    SELECT 1 FROM inventory_items i JOIN purchase_order_lines l ON upper(trim(l.sku)) = i.sku AND l.shop_id = i.shop_id
    JOIN purchase_orders p ON p.id = l.purchase_order_id
    WHERE i.id = NEW.item_id AND p.id != NEW.order_id AND p.status IN ('DRAFT', 'ORDERED', 'PARTIALLY_RECEIVED')
  );
END;
CREATE TRIGGER low_stock_reorder_no_update BEFORE UPDATE ON low_stock_reorder_drafts
BEGIN SELECT RAISE(ABORT, 'LOW_STOCK_REORDER_APPEND_ONLY'); END;
CREATE TRIGGER low_stock_reorder_no_delete BEFORE DELETE ON low_stock_reorder_drafts
BEGIN SELECT RAISE(ABORT, 'LOW_STOCK_REORDER_APPEND_ONLY'); END;
