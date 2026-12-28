-- Disposable integration test. Force deferred checks before rolling back.
BEGIN;
DO $test$
DECLARE
    brand uuid;
    product uuid;
    category uuid;
    variant uuid;
    cart uuid;
    purchase uuid;
    item uuid;
    attr uuid;
    val uuid;
BEGIN
    INSERT INTO app.brands(name, slug) VALUES ('Test','test') RETURNING id INTO brand;
    INSERT INTO app.categories(name, slug) VALUES ('Test','test') RETURNING id INTO category;
    BEGIN
        UPDATE app.categories SET parent_id = category WHERE id = category;
        RAISE EXCEPTION 'Category cycle accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    INSERT INTO app.products(brand_id,name,slug) VALUES (brand,'Shirt','shirt') RETURNING id INTO product;
    INSERT INTO app.product_categories(product_id,category_id,is_primary) VALUES (product,category,true);
    INSERT INTO app.product_images(product_id,object_key,alt_text,position) VALUES (product,'shirt','Shirt',0);
    INSERT INTO app.attributes(code,name) VALUES ('size','Size') RETURNING id INTO attr;
    INSERT INTO app.attribute_values(attribute_id,code,label) VALUES (attr,'m','M') RETURNING id INTO val;
    INSERT INTO app.product_variants(product_id,sku,price,option_key)
    VALUES (product,'SHIRT-M',25,attr::text || '=' || val::text) RETURNING id INTO variant;
    INSERT INTO app.variant_attribute_values(variant_id,attribute_id,value_id) VALUES (variant,attr,val);
    UPDATE app.products SET status='live', published_at=now() WHERE id=product;
    INSERT INTO app.inventory_movements(variant_id,kind,delta) VALUES (variant,'receipt',2);
    UPDATE app.product_variants SET stock=2 WHERE id=variant;
    SET CONSTRAINTS ALL IMMEDIATE;
    BEGIN
        DELETE FROM app.variant_attribute_values WHERE variant_id=variant;
        RAISE EXCEPTION 'Invalid option key accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        DELETE FROM app.product_images WHERE product_id=product;
        RAISE EXCEPTION 'Live product without image accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE app.product_variants SET stock=3 WHERE id=variant;
        RAISE EXCEPTION 'Untracked stock accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    SET CONSTRAINTS ALL DEFERRED;
    INSERT INTO app.carts(token_hash,expires_at) VALUES ('test',now()+interval '1 day') RETURNING id INTO cart;
    INSERT INTO app.cart_items(cart_id,variant_id,quantity) VALUES (cart,variant,1);
    INSERT INTO app.orders(cart_id,order_no,email,recipient,phone,line1,city,country,shipping_method,currency,subtotal,shipping_fee,tax,total)
    VALUES (cart,'T1','test@example.org','Test','123','A','B','US','standard','USD',25,2,1,28) RETURNING id INTO purchase;
    INSERT INTO app.order_items(order_id,variant_id,sku,product_name,brand_name,options,unit_price,quantity)
    VALUES (purchase,variant,'SHIRT-M','Shirt','Test','{"size":"M"}',25,1) RETURNING id INTO item;
    INSERT INTO app.order_status_history(order_id,seq,to_status) VALUES (purchase,1,'pending');
    INSERT INTO app.payments(order_id,amount) VALUES (purchase,28);
    UPDATE app.carts SET status='converted' WHERE id=cart;
    UPDATE app.product_variants SET stock=stock-1 WHERE id=variant;
    INSERT INTO app.inventory_movements(variant_id,order_item_id,kind,delta) VALUES (variant,item,'sale',-1);
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
    UPDATE app.orders SET status='cancelled' WHERE id=purchase;
    UPDATE app.payments SET status='cancelled' WHERE order_id=purchase;
    INSERT INTO app.order_status_history(order_id,seq,from_status,to_status) VALUES (purchase,2,'pending','cancelled');
    UPDATE app.product_variants SET stock=stock+1 WHERE id=variant;
    INSERT INTO app.inventory_movements(variant_id,order_item_id,kind,delta) VALUES (variant,item,'cancel',1);
    SET CONSTRAINTS ALL IMMEDIATE;
END $test$;
ROLLBACK;
