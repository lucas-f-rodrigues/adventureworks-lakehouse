CREATE OR REFRESH MATERIALIZED VIEW pedidos_erp
AS SELECT
    h.SalesOrderNumber as order_id,
    h.OrderDate as order_timestamp,
    h.CustomerID as customer_id,
    named_struct(
        'city', a.City,
        'state_province', a.StateProvince,
        'country_region', a.CountryRegion,
        'postal_code', a.PostalCode
    ) as shipping_address,
    'USD' as currency,
    CAST(NULL AS STRING) AS payment_method
from bronze.salesorderheader h
LEFT JOIN bronze.address a
    ON h.ShipToAddressID = a.AddressID
    AND a.__END_AT IS NULL
where h.__END_AT IS NULL;


CREATE OR REFRESH MATERIALIZED VIEW itens_pedido_erp(
    CONSTRAINT valor_confere EXPECT (ABS(valor_total - _line_total_erp) < 0.01)
) AS
SELECT
    h.SalesOrderNumber as order_id,
    row_number() OVER (PARTITION BY d.SalesOrderID ORDER BY d.SalesOrderDetailID) - 1 AS posicao,
    h.OrderDate as order_timestamp,
    d.ProductID as product_id,
    d.OrderQty as quantity,
    CAST(d.UnitPrice AS DECIMAL(10,2)) AS unit_price,
    d.UnitPriceDiscount as discount,
    CAST(d.OrderQty * d.UnitPrice * (1 - d.UnitPriceDiscount) AS DECIMAL(12,2)) AS valor_total,
    d.LineTotal as _line_total_erp
FROM bronze.salesorderdetail d
LEFT JOIN bronze.salesorderheader h
    ON d.SalesOrderID = h.SalesOrderID
    AND h.__END_AT IS NULL
where d.__END_AT IS NULL;
