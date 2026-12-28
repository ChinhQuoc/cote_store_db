CREATE TABLE app.orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cart_id uuid NOT NULL REFERENCES app.carts(id) ON DELETE RESTRICT,
    user_id uuid REFERENCES app.users(id) ON DELETE RESTRICT,
    order_no text NOT NULL,
    email text NOT NULL,
    recipient text NOT NULL,
    phone text NOT NULL,
    line1 text NOT NULL,
    line2 text,
    city text NOT NULL,
    region text,
    postal_code text,
    country char(2) NOT NULL,
    shipping_method text NOT NULL,
    currency char(3) NOT NULL,
    subtotal numeric(18,2) NOT NULL CHECK (subtotal >= 0 AND subtotal <> 'NaN'),
    shipping_fee numeric(18,2) NOT NULL CHECK (shipping_fee >= 0 AND shipping_fee <> 'NaN'),
    tax numeric(18,2) NOT NULL CHECK (tax >= 0 AND tax <> 'NaN'),
    total numeric(18,2) NOT NULL CHECK (total >= 0 AND total <> 'NaN'),
    status text NOT NULL DEFAULT 'pending',
    UNIQUE (order_no),
    UNIQUE (cart_id),
    CHECK (shipping_method IN ('standard','express','overnight')),
    CHECK (total = subtotal + shipping_fee + tax),
    CHECK (status IN ('pending','confirmed','shipped','delivered','cancelled')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX orders_customer ON app.orders(user_id, created_at);
CREATE INDEX orders_status ON app.orders(status, created_at);

CREATE TABLE app.order_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES app.orders(id) ON DELETE RESTRICT,
    variant_id uuid NOT NULL REFERENCES app.product_variants(id) ON DELETE RESTRICT,
    sku text NOT NULL,
    product_name text NOT NULL,
    brand_name text NOT NULL,
    options jsonb NOT NULL,
    unit_price numeric(18,2) NOT NULL CHECK (unit_price >= 0 AND unit_price <> 'NaN'),
    quantity integer NOT NULL CHECK (quantity > 0),
    UNIQUE (order_id,variant_id),
    CHECK (jsonb_typeof(options) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX order_items_variant ON app.order_items(variant_id);

CREATE TABLE app.order_status_history (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES app.orders(id) ON DELETE RESTRICT,
    actor_id uuid REFERENCES app.users(id) ON DELETE RESTRICT,
    from_status text,
    to_status text NOT NULL,
    reason text,
    seq integer NOT NULL,
    UNIQUE (order_id,seq),
    CHECK (seq >= 1 AND (seq=1) = (from_status IS NULL)),
    CHECK (CASE WHEN seq=1 THEN to_status='pending' WHEN from_status='pending' THEN to_status IN ('confirmed','cancelled') WHEN from_status='confirmed' THEN to_status IN ('shipped','cancelled') WHEN from_status='shipped' THEN to_status='delivered' ELSE false END),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX history_actor ON app.order_status_history(actor_id);

CREATE TABLE app.payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES app.orders(id) ON DELETE RESTRICT,
    method text NOT NULL DEFAULT 'cod',
    status text NOT NULL DEFAULT 'pending',
    amount numeric(18,2) NOT NULL CHECK (amount >= 0 AND amount <> 'NaN'),
    provider text,
    external_ref text,
    paid_at timestamptz,
    CHECK (method='cod'),
    CHECK (status IN ('pending','paid','failed','cancelled')),
    CHECK (external_ref IS NULL OR provider IS NOT NULL),
    CHECK ((status='paid') = (paid_at IS NOT NULL)),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX payments_order ON app.payments(order_id, created_at);
CREATE UNIQUE INDEX payments_provider ON app.payments(provider, external_ref) WHERE external_ref IS NOT NULL;
CREATE UNIQUE INDEX payments_paid ON app.payments(order_id) WHERE status='paid';

CREATE FUNCTION app.check_order_state() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    purchase app.orders%ROWTYPE;
BEGIN
    SELECT * INTO purchase FROM app.orders
    WHERE id = (to_jsonb(NEW)->>TG_ARGV[0])::uuid FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF NOT EXISTS (
        SELECT FROM app.carts WHERE id = purchase.cart_id AND status = 'converted'
        AND user_id IS NOT DISTINCT FROM purchase.user_id
    ) OR purchase.subtotal IS DISTINCT FROM (
        SELECT sum(unit_price * quantity) FROM app.order_items WHERE order_id = purchase.id
    ) OR purchase.status IS DISTINCT FROM (
        SELECT to_status FROM app.order_status_history WHERE order_id = purchase.id ORDER BY seq DESC LIMIT 1
    ) OR EXISTS (
        SELECT FROM app.order_status_history h WHERE h.order_id = purchase.id AND h.seq > 1
        AND NOT EXISTS (SELECT FROM app.order_status_history prev WHERE prev.order_id = h.order_id
                        AND prev.seq = h.seq - 1 AND prev.to_status = h.from_status)
    ) OR NOT EXISTS (
        SELECT FROM app.payments WHERE order_id = purchase.id AND amount = purchase.total
        AND status = CASE purchase.status WHEN 'delivered' THEN 'paid'
                     WHEN 'cancelled' THEN 'cancelled' ELSE 'pending' END
    ) OR EXISTS (
        SELECT FROM app.payments WHERE order_id = purchase.id
        AND (amount <> purchase.total OR (status = 'paid' AND purchase.status <> 'delivered')
             OR (status = 'pending' AND purchase.status IN ('cancelled','delivered')))
    ) THEN
        RAISE EXCEPTION 'Inconsistent order %', purchase.id USING ERRCODE='23514';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER order_integrity AFTER INSERT OR UPDATE ON app.orders
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_state('id');
CREATE CONSTRAINT TRIGGER order_integrity AFTER INSERT OR UPDATE ON app.payments
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_state('order_id');
CREATE CONSTRAINT TRIGGER order_integrity AFTER INSERT OR UPDATE ON app.order_items
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_state('order_id');
CREATE CONSTRAINT TRIGGER order_integrity AFTER INSERT OR UPDATE ON app.order_status_history
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_order_state('order_id');
