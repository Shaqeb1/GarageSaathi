-- Optional historical link between non-posting document references. This does
-- not establish a credit amount, liability, tax effect or supplier payment.
ALTER TABLE supplier_credit_references ADD COLUMN invoice_reference_id TEXT REFERENCES supplier_invoice_references(id);
CREATE INDEX supplier_credit_invoice_reference ON supplier_credit_references(invoice_reference_id);
CREATE TRIGGER supplier_credit_invoice_reference_guard BEFORE INSERT ON supplier_credit_references
WHEN NEW.invoice_reference_id IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'SUPPLIER_CREDIT_INVOICE_LINK_INVALID') WHERE NOT EXISTS (
    SELECT 1 FROM purchase_receipt_returns rt
    JOIN purchase_receipt_stock_posts p ON p.id=rt.stock_post_id
    JOIN purchase_order_receipt_lines receipt ON receipt.id=p.receipt_line_id
    JOIN supplier_invoice_references inv ON inv.id=NEW.invoice_reference_id
    WHERE rt.id=NEW.purchase_return_id AND rt.shop_id=NEW.shop_id
      AND inv.purchase_order_id=receipt.purchase_order_id AND inv.shop_id=NEW.shop_id
      AND NOT EXISTS (SELECT 1 FROM supplier_invoice_reference_voids v WHERE v.reference_id=inv.id)
  );
END;
