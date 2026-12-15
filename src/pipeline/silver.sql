create OR REFRESH STREAMING TABLE pedidos_marketplace_validados (
    CONSTRAINT email_valido EXPECT (customer_email RLIKE '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$' ),
    CONSTRAINT item_preenchido EXPECT (items IS NOT NULL AND size(items) > 0) ON VIOLATION FAIL UPDATE,
    CONSTRAINT cliente_informado EXPECT (customer_id IS NOT NULL)  ON VIOLATION DROP ROW,
    CONSTRAINT cliente_existe    EXPECT (_cliente_existe)          ON VIOLATION DROP ROW

)
AS SELECT 
    currency, 
    customer_email, 
    p.customer_id, 
    items, 
    order_id, 
    to_timestamp(order_timestamp) AS order_timestamp, 
    payment_method, 
    shipping_address, 
    coupon_code, 
    _rescued_data, 
    _source_file, 
    _ingested_at,
    c.customer_id IS NOT NULL AS _cliente_existe
FROM STREAM (bronze.pedidos_marketplace_raw) as p 
LEFT JOIN clientes c ON p.customer_id = c.customer_id;

CREATE OR REFRESH STREAMING TABLE pedidos_marketplace;

CREATE FLOW dedup_pedidos_marketplace AS
AUTO CDC INTO pedidos_marketplace
FROM STREAM(pedidos_marketplace_validados)
KEYS (order_id)
SEQUENCE BY _ingested_at
COLUMNS * EXCEPT (_cliente_existe)
STORED AS SCD TYPE 1;


CREATE OR REFRESH MATERIALIZED VIEW itens_pedido_marketplace(
    CONSTRAINT quantidade_positiva EXPECT (quantity > 0 ) ON VIOLATION FAIL UPDATE,
    CONSTRAINT valor_existente EXPECT (unit_price is not null) ,
    CONSTRAINT produto_existe EXPECT (_produto_existe)      -- sem ON VIOLATION = warn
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
),

itens AS (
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
    item.discount as discount
from pedidos p 
LATERAL VIEW posexplode(p.items) AS posicao, item
)

SELECT                                      -- o SELECT final só junta com produtos
    i.*,
    CAST(i.quantity * i.unit_price * (1 - i.discount) AS DECIMAL(12,2)) AS valor_total,
    pr.product_id IS NOT NULL AS _produto_existe
FROM itens i
LEFT JOIN produtos pr ON i.product_id = pr.product_id;


CREATE OR REFRESH MATERIALIZED VIEW clientes AS
SELECT 
    CustomerID   AS customer_id,
    concat_ws(' ', FirstName, LastName) AS full_name,
    EmailAddress AS email,
    Phone        AS phone,
    CompanyName  AS company_name
FROM bronze.customer
WHERE __END_AT IS NULL;

CREATE OR REFRESH MATERIALIZED VIEW produtos AS
SELECT 
    ProductID AS product_id,
    p.name as product_name,
    pc.Name as category_name, 
    pai.Name      AS parent_category_name,
    ProductNumber AS product_number,
    ListPrice     AS list_price,
    StandardCost  AS standard_cost
FROM bronze.product p
LEFT JOIN bronze.productcategory pc
  ON p.ProductCategoryID = pc.ProductCategoryID
 AND pc.__END_AT IS NULL          -- no ON: filtra a categoria sem eliminar o produto
LEFT JOIN bronze.productcategory pai
  ON pc.ParentProductCategoryID = pai.ProductCategoryID
 AND pai.__END_AT IS NULL
WHERE p.__END_AT IS NULL;