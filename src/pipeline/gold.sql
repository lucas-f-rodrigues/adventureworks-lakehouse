CREATE OR REFRESH MATERIALIZED VIEW gold.dim_canal
AS
SELECT * from VALUES
    (1, 'ERP'),
    (2, 'Marketplace')
AS t(canal_id, nome_canal);



CREATE OR REFRESH MATERIALIZED VIEW gold.dim_cliente
AS
SELECT 
    customer_id, 
    full_name, 
    email, 
    phone, 
    company_name
FROM silver.clientes
UNION ALL
SELECT 
    -1 AS customer_id, 
    'Cliente não identificado' AS full_name,
    CAST(NULL AS STRING) AS email,
    CAST(NULL AS STRING) AS phone,
    CAST(NULL AS STRING) AS company_name;



CREATE OR REFRESH MATERIALIZED VIEW gold.dim_produto
AS
SELECT 
    product_id, 
    product_name, 
    category_name, 
    parent_category_name, 
    product_number, 
    list_price, 
    standard_cost
FROM silver.produtos
UNION ALL
SELECT * FROM VALUES(
    -1, 'Produto não cadastrado', 'Não cadastrado', 'Não cadastrado', CAST(NULL AS STRING), CAST(NULL AS DECIMAL(19,4)), CAST(NULL AS DECIMAL(19,4)) 
) 
AS t(
    product_id, product_name, category_name, parent_category_name, product_number, list_price, standard_cost
);



CREATE OR REFRESH MATERIALIZED VIEW gold.dim_local
AS
WITH
db_local as (
    SELECT
        upper(trim(shipping_address.postal_code )) AS postal_code, 
        upper(trim(shipping_address.city )) AS city, 
        upper(trim(shipping_address.state_province )) AS state_province, 
        upper(trim(shipping_address.country_region )) AS country_region
    FROM silver.pedidos_erp
    WHERE shipping_address.city IS NOT NULL
    UNION
    SELECT
        upper(trim(shipping_address.postal_code )) AS postal_code, 
        upper(trim(shipping_address.city )) AS city, 
        upper(trim(shipping_address.state_province )) AS state_province, 
        upper(trim(shipping_address.country_region )) AS country_region
    FROM silver.pedidos_marketplace
    WHERE shipping_address.city IS NOT NULL
)

SELECT
    xxhash64(concat_ws('|',
        coalesce(upper(trim(country_region)), ''),
        coalesce(upper(trim(state_province)), ''),
        coalesce(upper(trim(city)), ''),
        coalesce(upper(trim(postal_code)), '')   
    )) AS local_id,
    postal_code,
    city,
    state_province,
    country_region
FROM db_local

UNION ALL

SELECT * FROM VALUES (
    CAST(-1 AS BIGINT), CAST(NULL AS STRING), 'LOCAL NÃO INFORMADO', 'NÃO INFORMADO', 'NÃO INFORMADO'
)
AS t(
    local_id, postal_code, city, state_province, country_region
);



CREATE OR REFRESH MATERIALIZED VIEW gold.dim_condicao
AS
WITH
db_condicao as (
    SELECT
        upper(trim(currency)) AS currency, 
        upper(trim(payment_method)) AS payment_method, 
        CAST(NULL AS STRING) AS coupon_code
    FROM silver.pedidos_erp

    UNION

    SELECT
        upper(trim(currency)) AS currency, 
        upper(trim(payment_method)) AS payment_method, 
        upper(trim(coupon_code)) AS coupon_code
    FROM silver.pedidos_marketplace
)

SELECT 
    xxhash64(concat_ws('|',
        coalesce(upper(trim(currency)), ''),
        coalesce(upper(trim(payment_method)), ''),
        coalesce(upper(trim(coupon_code)), '')
    )) AS condicao_id, 
    currency, 
    coalesce(payment_method,'NÃO INFORMADO') AS payment_method, 
    coalesce(coupon_code,'SEM CUPOM') AS coupon_code
FROM db_condicao;



CREATE OR REFRESH MATERIALIZED VIEW gold.fato_vendas
CLUSTER BY (data_analise, product_id)
AS
WITH 
vendas AS (
    SELECT
        1 AS canal_id, 
        coalesce(CAST(p.customer_id AS INT), -1) AS customer_id,
        coalesce(CAST(i.product_id AS INT), -1) AS product_id,
        CASE
            WHEN p.shipping_address.city IS NULL THEN CAST(-1 AS BIGINT)
            ELSE xxhash64(concat_ws('|',
                coalesce(upper(trim(p.shipping_address.country_region)), ''),
                coalesce(upper(trim(p.shipping_address.state_province)), ''),
                coalesce(upper(trim(p.shipping_address.city)), ''),
                coalesce(upper(trim(p.shipping_address.postal_code)), '')   
            )) 
        END AS local_id, 
        xxhash64(concat_ws('|',
            coalesce(upper(trim(p.currency)), ''),
            coalesce(upper(trim(p.payment_method)), ''),
            coalesce(upper(trim(CAST(NULL AS STRING))), '')
        )) AS condicao_id,
        CAST(i.order_timestamp as DATE) AS data_pedido, 
        i.order_id, 
        i.posicao,
        CAST(i.quantity AS INT) AS quantity, 
        i.unit_price, 
        CAST(i.discount AS DECIMAL(5,4)) AS discount, 
        i.valor_total

    FROM silver.itens_pedido_erp i
    LEFT JOIN silver.pedidos_erp p 
    ON i.order_id = p.order_id

    UNION ALL

    SELECT 
        2 AS canal_id, 
        CASE 
            WHEN pm.flag_cliente_existe THEN CAST(pm.customer_id AS INT) 
            ELSE -1 
        END AS customer_id,
        CASE 
            WHEN im.flag_produto_existe THEN CAST(im.product_id AS INT) 
            ELSE -1 
        END AS product_id,
        CASE
            WHEN pm.shipping_address.city IS NULL THEN CAST(-1 AS BIGINT)
            ELSE xxhash64(concat_ws('|',
                coalesce(upper(trim(pm.shipping_address.country_region)), ''),
                coalesce(upper(trim(pm.shipping_address.state_province)), ''),
                coalesce(upper(trim(pm.shipping_address.city)), ''),
                coalesce(upper(trim(pm.shipping_address.postal_code)), '')   
            )) 
        END AS local_id, 
        xxhash64(concat_ws('|',
            coalesce(upper(trim(pm.currency)), ''),
            coalesce(upper(trim(pm.payment_method)), ''),
            coalesce(upper(trim(pm.coupon_code)), '')
        )) AS condicao_id,
        CAST(im.order_timestamp as DATE) AS data_pedido, 
        im.order_id, 
        im.posicao,
        CAST(im.quantity AS INT) AS quantity, 
        im.unit_price, 
        CAST(im.discount AS DECIMAL(5,4)) AS discount, 
        im.valor_total
    
    FROM silver.itens_pedido_marketplace im
    LEFT JOIN silver.pedidos_marketplace pm 
    ON im.order_id = pm.order_id
)

SELECT
    v.canal_id, 
    v.customer_id, 
    v.product_id, 
    v.local_id, 
    v.condicao_id, 
    v.data_pedido, 
    CASE 
        WHEN canal_id = 1 and data_pedido <= '2008-12-31' THEN add_months(data_pedido, 18 * 12) 
        ELSE data_pedido 
    END AS data_analise,
    v.order_id, 
    v.posicao,
    v.quantity, 
    v.unit_price, 
    v.discount, 
    v.valor_total, 
    CAST(v.quantity * dp.standard_cost AS DECIMAL(12,2)) AS custo_total, 
    CAST(v.valor_total - custo_total AS DECIMAL(12,2)) AS margem
FROM vendas v
LEFT JOIN gold.dim_produto dp
ON v.product_id = dp.product_id;



CREATE OR REFRESH MATERIALIZED VIEW gold.dim_data
AS
with
limites as (
    SELECT
    MIN(data_pedido) AS data_min, 
    MAX(data_analise) AS data_max
    FROM gold.fato_vendas
),
dias as (
SELECT
    explode(sequence(data_min, data_max, INTERVAL 1 DAY)) AS data
FROM limites
)

SELECT 
    data,
    YEAR(data) AS ano,
    MONTH(data) AS mes,
    element_at(
        ARRAY('Janeiro', 'Fevereiro','Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro','Outubro', 'Novembro', 'Dezembro'), CAST(MONTH(data) AS INT)) AS nome_mes,
    QUARTER(data) AS trimestre,
    dayofweek(data) AS dia_semana,
    element_at(
        ARRAY('Domingo','Segunda','Terça','Quarta','Quinta','Sexta','Sábado'), CAST(dayofweek(data) AS INT)) AS nome_dia_semana,
    dayofweek(data) IN (1, 7) AS fim_de_semana
FROM dias;




