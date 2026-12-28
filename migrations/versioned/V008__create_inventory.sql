CREATE TABLE app.inventory_movements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id uuid NOT NULL REFERENCES app.product_variants(id) ON DELETE RESTRICT,
    order_item_id uuid REFERENCES app.order_items(id) ON DELETE RESTRICT,
    actor_id uuid REFERENCES app.users(id) ON DELETE RESTRICT,
    kind text NOT NULL,
    delta integer NOT NULL,
    reason text,
    CHECK (delta <> 0),
    CHECK (CASE kind WHEN 'receipt' THEN delta>0 AND order_item_id IS NULL WHEN 'adjustment' THEN nullif(trim(reason),'') IS NOT NULL AND order_item_id IS NULL WHEN 'sale' THEN delta<0 AND order_item_id IS NOT NULL WHEN 'cancel' THEN delta>0 AND order_item_id IS NOT NULL ELSE false END),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX movements_variant ON app.inventory_movements(variant_id, created_at);
CREATE INDEX movements_actor ON app.inventory_movements(actor_id);
CREATE UNIQUE INDEX movements_once ON app.inventory_movements(order_item_id, kind) WHERE order_item_id IS NOT NULL;

-- The application updates the balance and inserts the ledger entry in one transaction.
CREATE FUNCTION app.check_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    vid uuid := (to_jsonb(NEW)->>TG_ARGV[0])::uuid;
    balance integer;
BEGIN
    SELECT stock INTO balance FROM app.product_variants WHERE id = vid FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF balance <> (SELECT coalesce(sum(delta),0) FROM app.inventory_movements WHERE variant_id = vid) THEN
        RAISE EXCEPTION 'Stock mismatch for %', vid USING ERRCODE='23514';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER stock_balance AFTER INSERT OR UPDATE OF stock ON app.product_variants
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_stock('id');
CREATE CONSTRAINT TRIGGER movement_balance AFTER INSERT ON app.inventory_movements
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_stock('variant_id');

CREATE FUNCTION app.check_order_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    oid uuid;
BEGIN
    IF TG_TABLE_NAME = 'inventory_movements' THEN
        SELECT order_id INTO oid FROM app.order_items WHERE id = NEW.order_item_id;
    ELSE
        oid := (to_jsonb(NEW)->>TG_ARGV[0])::uuid;
    END IF;
    IF EXISTS (
        SELECT FROM app.order_items i JOIN app.orders o ON o.id = i.order_id
        LEFT JOIN app.inventory_movements s ON s.order_item_id = i.id AND s.kind = 'sale'
        LEFT JOIN app.inventory_movements c ON c.order_item_id = i.id AND c.kind = 'cancel'
        WHERE i.order_id = oid AND (
            s.variant_id IS DISTINCT FROM i.variant_id OR s.delta <> -i.quantity
            OR (o.status = 'cancelled') <> (c.id IS NOT NULL)
            OR c.variant_id <> i.variant_id OR c.delta <> i.quantity
        )
    ) THEN
        RAISE EXCEPTION 'Order stock mismatch for %', oid USING ERRCODE='23514';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER check_sale AFTER INSERT ON app.inventory_movements
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_stock();
CREATE CONSTRAINT TRIGGER check_sale AFTER INSERT OR UPDATE ON app.orders
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_stock('id');
CREATE CONSTRAINT TRIGGER check_sale AFTER INSERT ON app.order_items
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_stock('order_id');

DO $permissions$
BEGIN
    EXECUTE format('REVOKE UPDATE, DELETE ON app.inventory_movements, app.order_status_history, app.order_items FROM %I', current_database() || '_app');
    EXECUTE format('REVOKE DELETE ON app.orders, app.payments FROM %I', current_database() || '_app');
END $permissions$;
