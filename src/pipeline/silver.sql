create OR REFRESH STREAMING TABLE pedidos_marketplace_validados (
    CONSTRAINT cliente_informado EXPECT (customer_id is not null) ON VIOLATION DROP ROW,
    CONSTRAINT email_valido EXPECT (customer_email RLIKE '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$' ),
    CONSTRAINT item_preenchido EXPECT (items IS NOT NULL AND size(items) > 0) ON VIOLATION FAIL UPDATE

)
AS SELECT 
    currency, 
    customer_email, 
    customer_id, 
    items, 
    order_id, 
    to_timestamp(order_timestamp) AS order_timestamp, 
    payment_method, 
    shipping_address, 
    coupon_code, 
    _rescued_data, 
    _source_file, 
    _ingested_at
FROM STREAM (bronze.pedidos_marketplace_raw);

CREATE OR REFRESH STREAMING TABLE pedidos_marketplace;

CREATE FLOW dedup_pedidos_marketplace AS
AUTO CDC INTO pedidos_marketplace
FROM STREAM(pedidos_marketplace_validados)
KEYS (order_id)
SEQUENCE BY _ingested_at
STORED AS SCD TYPE 1;