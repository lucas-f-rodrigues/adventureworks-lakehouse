CREATE OR REFRESH MATERIALIZED VIEW gold.faturamento_diario 
AS
SELECT
    dd.data, 
    dd.ano, 
    dd.mes, 
    dd.nome_mes,
    dc.nome_canal,
    COUNT(DISTINCT fv.order_id) as qtd_pedidos,
    COUNT(DISTINCT fv.product_id) as qtd_produtos_distintos,
    SUM(fv.quantity) as qtd_unidades,
    SUM(fv.valor_total) as receita_total,
    SUM(fv.custo_total) as custo_total,
    SUM(fv.margem) as margem_total,
    ROUND(try_divide(SUM(fv.margem),
           SUM(CASE WHEN fv.custo_total IS NOT NULL THEN fv.valor_total END)
    ) * 100, 2) AS margem_pct
FROM gold.fato_vendas fv
INNER JOIN gold.dim_data dd
ON fv.data_analise = dd.data
INNER JOIN gold.dim_canal dc
ON fv.canal_id = dc.canal_id
GROUP BY dd.data, dd.ano, dd.mes, dd.nome_mes, dc.nome_canal;



CREATE OR REFRESH MATERIALIZED VIEW gold.top_produtos
AS
SELECT
    dp.product_id,
    dp.product_name,
    dp.category_name,
    dp.parent_category_name,
    SUM(fv.quantity) as qtd_unidades,
    SUM(fv.valor_total) as receita_total,
    SUM(fv.margem) as margem_total,
    ROUND(try_divide(SUM(fv.margem),
           SUM(CASE WHEN fv.custo_total IS NOT NULL THEN fv.valor_total END)
    ) * 100, 2) AS margem_pct,
    DENSE_RANK() OVER (ORDER BY SUM(fv.valor_total) DESC) AS ranking
FROM gold.fato_vendas fv
INNER JOIN gold.dim_produto dp
ON fv.product_id = dp.product_id
GROUP BY dp.product_id, dp.product_name, dp.category_name, dp.parent_category_name;



CREATE OR REFRESH MATERIALIZED VIEW gold.clientes_receita 
AS
SELECT
    dc.customer_id,
    dc.full_name,
    COUNT(DISTINCT fv.order_id) as qtd_pedidos,
    SUM(fv.valor_total) as receita_total,
    round(SUM(fv.valor_total) / COUNT(DISTINCT fv.order_id), 2) as ticket_medio,
    MIN(fv.data_analise) as primeira_compra,
    MAX(fv.data_analise) as ultima_compra,
    DENSE_RANK() OVER (ORDER BY SUM(fv.valor_total) DESC) as ranking
FROM gold.fato_vendas fv 
INNER JOIN gold.dim_cliente dc
on fv.customer_id = dc.customer_id
GROUP BY     dc.customer_id, dc.full_name;



CREATE OR REFRESH MATERIALIZED VIEW gold.vendas_regiao
AS
SELECT
    dl.country_region,
    dl.state_province,
    dc.nome_canal,
    COUNT(DISTINCT CASE WHEN fv.customer_id <> -1 THEN fv.customer_id END) as qtd_clientes_distintos,
    COUNT(DISTINCT fv.order_id) as qtd_pedidos,
    SUM(fv.valor_total) as receita_total
FROM gold.fato_vendas fv
INNER JOIN gold.dim_local dl
ON fv.local_id = dl.local_id
INNER JOIN gold.dim_canal dc
ON fv.canal_id = dc.canal_id
GROUP BY    dl.country_region, dl.state_province, dc.nome_canal;