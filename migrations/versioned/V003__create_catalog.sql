CREATE TABLE app.categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_id uuid REFERENCES app.categories(id) ON DELETE RESTRICT,
    name text NOT NULL,
    slug text NOT NULL,
    position integer NOT NULL DEFAULT 0 CHECK (position >= 0),
    UNIQUE (slug),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX categories_parent ON app.categories(parent_id, position);

CREATE FUNCTION app.validate_category_tree() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_advisory_xact_lock(743201);
    IF EXISTS (
        WITH RECURSIVE ancestors(id) AS (
            SELECT NEW.parent_id UNION
            SELECT c.parent_id FROM app.categories c JOIN ancestors a ON c.id = a.id
        ) SELECT FROM ancestors WHERE id = NEW.id
    ) THEN
        RAISE EXCEPTION 'Category cycle' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER category_tree AFTER INSERT OR UPDATE OF parent_id ON app.categories
FOR EACH ROW EXECUTE FUNCTION app.validate_category_tree();

CREATE TABLE app.brands (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL,
    slug text NOT NULL,
    UNIQUE (slug),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX brands_name ON app.brands(lower(name));

CREATE TABLE app.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    brand_id uuid NOT NULL REFERENCES app.brands(id) ON DELETE RESTRICT,
    name text NOT NULL,
    slug text NOT NULL,
    description text,
    care text,
    status text NOT NULL DEFAULT 'draft',
    published_at timestamptz,
    featured_rank integer CHECK (featured_rank >= 0),
    UNIQUE (slug),
    CHECK (status IN ('draft','live','archived')),
    CHECK (status <> 'live' OR published_at IS NOT NULL),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX products_brand ON app.products(brand_id);
CREATE INDEX products_published ON app.products(status, published_at);
CREATE INDEX products_featured ON app.products(status, featured_rank);

CREATE TABLE app.product_categories (
    product_id uuid NOT NULL REFERENCES app.products(id) ON DELETE CASCADE,
    category_id uuid NOT NULL REFERENCES app.categories(id) ON DELETE CASCADE,
    is_primary boolean NOT NULL DEFAULT false,
    PRIMARY KEY (product_id,category_id),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX categories_products ON app.product_categories(category_id, product_id);
CREATE UNIQUE INDEX products_primary ON app.product_categories(product_id) WHERE is_primary;
