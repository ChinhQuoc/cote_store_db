CREATE TABLE app.attributes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code text NOT NULL,
    name text NOT NULL,
    UNIQUE (code),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.attribute_values (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    attribute_id uuid NOT NULL REFERENCES app.attributes(id) ON DELETE RESTRICT,
    code text NOT NULL,
    label text NOT NULL,
    swatch_hex text,
    position integer NOT NULL DEFAULT 0 CHECK (position >= 0),
    UNIQUE (attribute_id,code),
    UNIQUE (attribute_id,id),
    CHECK (swatch_hex SIMILAR TO '#[0-9A-Fa-f]{6}'),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.product_variants (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES app.products(id) ON DELETE RESTRICT,
    sku text NOT NULL,
    option_key text NOT NULL DEFAULT '',
    price numeric(18,2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'),
    compare_at numeric(18,2) CHECK (compare_at >= 0 AND compare_at <> 'NaN'),
    stock integer NOT NULL DEFAULT 0 CHECK (stock >= 0),
    active boolean NOT NULL DEFAULT true,
    UNIQUE (sku),
    UNIQUE (product_id,option_key),
    CHECK (sku = upper(trim(sku)) AND sku <> ''),
    CHECK (compare_at > price),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX variants_price ON app.product_variants(product_id, active, price);

CREATE TABLE app.variant_attribute_values (
    variant_id uuid NOT NULL REFERENCES app.product_variants(id) ON DELETE CASCADE,
    attribute_id uuid NOT NULL REFERENCES app.attributes(id) ON DELETE CASCADE,
    value_id uuid NOT NULL,
    PRIMARY KEY (variant_id,attribute_id),
    FOREIGN KEY (attribute_id,value_id) REFERENCES app.attribute_values(attribute_id,id) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX variants_values ON app.variant_attribute_values(attribute_id, value_id);
