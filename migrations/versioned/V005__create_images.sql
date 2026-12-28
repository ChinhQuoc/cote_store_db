CREATE TABLE app.product_images (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES app.products(id) ON DELETE CASCADE,
    object_key text NOT NULL,
    alt_text text NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    UNIQUE (object_key),
    UNIQUE (product_id,position),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.variant_images (
    variant_id uuid NOT NULL REFERENCES app.product_variants(id) ON DELETE CASCADE,
    image_id uuid NOT NULL REFERENCES app.product_images(id) ON DELETE CASCADE,
    position integer NOT NULL CHECK (position >= 0),
    PRIMARY KEY (variant_id,image_id),
    UNIQUE (variant_id,position),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX images_variants ON app.variant_images(image_id);

CREATE FUNCTION app.check_image_link() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM app.product_images i JOIN app.product_variants v USING (product_id)
        WHERE i.id = NEW.image_id AND v.id = NEW.variant_id
    ) THEN
        RAISE EXCEPTION 'Image and SKU must share a product' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER image_link BEFORE INSERT OR UPDATE ON app.variant_images
FOR EACH ROW EXECUTE FUNCTION app.check_image_link();

-- Validate the final state, allowing a complete product to be edited in one transaction.
CREATE FUNCTION app.check_product() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    pid uuid;
    publication text;
BEGIN
    IF TG_TABLE_NAME = 'products' THEN
        pid := NEW.id;
    ELSIF TG_TABLE_NAME = 'variant_attribute_values' THEN
        SELECT product_id INTO pid FROM app.product_variants
        WHERE id = coalesce(NEW.variant_id, OLD.variant_id);
        IF TG_OP = 'UPDATE' AND OLD.variant_id <> NEW.variant_id THEN
            RAISE EXCEPTION 'Replace the SKU link with delete and insert' USING ERRCODE='23514';
        END IF;
    ELSE
        pid := coalesce(NEW.product_id, OLD.product_id);
        IF TG_OP = 'UPDATE' AND OLD.product_id <> NEW.product_id THEN
            RAISE EXCEPTION 'Cannot move catalog rows between products' USING ERRCODE='23514';
        END IF;
    END IF;
    SELECT status INTO publication FROM app.products WHERE id = pid FOR NO KEY UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF publication = 'live' AND (
        NOT EXISTS (SELECT FROM app.product_categories WHERE product_id = pid AND is_primary)
        OR NOT EXISTS (SELECT FROM app.product_variants WHERE product_id = pid AND active)
        OR NOT EXISTS (SELECT FROM app.product_images WHERE product_id = pid)
    ) THEN
        RAISE EXCEPTION 'Incomplete live product %', pid USING ERRCODE='23514';
    END IF;
    IF EXISTS (
        SELECT FROM app.product_variants v
        WHERE v.product_id = pid AND v.option_key <> coalesce((
            SELECT string_agg(attribute_id::text || '=' || value_id::text, ',' ORDER BY attribute_id)
            FROM app.variant_attribute_values WHERE variant_id = v.id
        ), '')
    ) OR (
        SELECT count(DISTINCT ARRAY(
            SELECT attribute_id FROM app.variant_attribute_values
            WHERE variant_id = v.id ORDER BY attribute_id
        )) FROM app.product_variants v WHERE product_id = pid AND active
    ) > 1 THEN
        RAISE EXCEPTION 'Invalid SKU options for %', pid USING ERRCODE='23514';
    END IF;
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER product_integrity AFTER INSERT OR UPDATE ON app.products
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_product();
CREATE CONSTRAINT TRIGGER product_integrity AFTER INSERT OR UPDATE OR DELETE ON app.product_categories
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_product();
CREATE CONSTRAINT TRIGGER product_integrity AFTER INSERT OR UPDATE OR DELETE ON app.product_variants
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_product();
CREATE CONSTRAINT TRIGGER product_integrity AFTER INSERT OR UPDATE OR DELETE ON app.variant_attribute_values
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_product();
CREATE CONSTRAINT TRIGGER product_integrity AFTER INSERT OR UPDATE OR DELETE ON app.product_images
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.check_product();
