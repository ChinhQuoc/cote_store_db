CREATE TABLE app.carts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid REFERENCES app.users(id) ON DELETE RESTRICT,
    token_hash bytea,
    expires_at timestamptz,
    status text NOT NULL DEFAULT 'active',
    CHECK (status IN ('active','merged','converted','expired')),
    CHECK (num_nonnulls(user_id,token_hash) = 1),
    CHECK (user_id IS NOT NULL OR expires_at IS NOT NULL),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX carts_token ON app.carts(token_hash) WHERE token_hash IS NOT NULL;
CREATE UNIQUE INDEX carts_active ON app.carts(user_id) WHERE status='active' AND user_id IS NOT NULL;
CREATE INDEX carts_expiry ON app.carts(status, expires_at);

CREATE TABLE app.cart_items (
    cart_id uuid NOT NULL REFERENCES app.carts(id) ON DELETE CASCADE,
    variant_id uuid NOT NULL REFERENCES app.product_variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (cart_id,variant_id),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX cart_items_variant ON app.cart_items(variant_id);
