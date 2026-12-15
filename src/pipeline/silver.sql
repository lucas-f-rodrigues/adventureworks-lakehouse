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


CREATE OR REFRESH MATERIALIZED VIEW itens_pedido_marketplace(
    CONSTRAINT quantidade_positiva EXPECT (quantity > 0 ) ON VIOLATION FAIL UPDATE,
    CONSTRAINT valor_existente EXPECT (unit_price is not null) 
)
AS
WITH pedidos as (
    SELECT 
        order_id,
        order_timestamp,
        items,
        from_json(_rescued_data,
                    'struct<items: array<struct<unit_price: string>>>') as resgate
    FROM pedidos_marketplace
)

SELECT
    order_id,
    posicao, 
    order_timestamp,
    item.product_id as product_id, 
    item.quantity as quantity, 
    coalesce(
    item.unit_price,                                          -- o preço normal, quando existe
    CAST(replace(element_at(p.resgate.items, posicao + 1).unit_price, ',', '.') AS DECIMAL(10,2))  -- senão, o resgatado: "1431,50" → 1431.50
    ) AS unit_price,
    item.discount as discount,
    CAST(quantity * unit_price * (1 - discount) AS DECIMAL(12,2)) AS valor_total
from pedidos p 
LATERAL VIEW posexplode(p.items) AS posicao, item;