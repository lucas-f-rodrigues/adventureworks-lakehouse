-- Bronze: esperado: 4 linhas
--   680: 1 linha, fechada (__END_AT preenchido) -> DELETE
--   706: 1 linha, aberta
--   707: 2 linhas -> OrderQty 2 fechada, OrderQty 7 aberta (o 10 e o 12 não aparecem: limite do CT)
SELECT * FROM adw_dev.bronze.salesorderdetail
WHERE SalesOrderID = '<pedido>'
ORDER BY ProductID, __START_AT.__cdc_internal_value;

-- silver: 2 itens (706 com 1331.30 e 707 com 220.44), 
-- valor_total ≈ _line_total_erp e posicao 0 e 1;
SELECT * FROM adw_dev.silver.itens_pedido_erp
WHERE order_id = 'SO<pedido>';

-- gold: 2 linhas, com data_analise = data_pedido (sem os +18 anos);
SELECT * FROM adw_dev.gold.fato_vendas
WHERE order_id = 'SO<pedido>';

-- total: 3934853.44.
SELECT SUM(valor_total) as total_vendas FROM adw_dev.gold.fato_vendas;