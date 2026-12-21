-- ===== CENÁRIO 1: INSERT (pedido novo com 3 itens) =====
DECLARE @pedido INT = NEXT VALUE FOR SalesLT.SalesOrderNumber;
SELECT @pedido AS pedido_criado;   -- anote esse número!

INSERT INTO SalesLT.SalesOrderHeader (
    SalesOrderID,
    OrderDate,
    DueDate,
    CustomerID,
    ShipToAddressID,
    BillToAddressID,
    ShipMethod
) VALUES (
    @pedido,
    '2026-12-21',
    '2026-12-31',
    29485,
    1086,
    1086,
    'CARGO TRANSPORT 5'
);
INSERT INTO SalesLT.SalesOrderDetail (
    SalesOrderID,
    OrderQty,
    ProductID,
    UnitPrice,
    UnitPriceDiscount
) VALUES (
    @pedido,
    3,
    680,
    1431.5000,
    0.09
), (
    @pedido,
    1,
    706,
    1431.5000,
    0.07
), (    
    @pedido,
    2,
    707,
    34.9900,
    0.10
    );

-- ===== CENÁRIO 2: 3 UPDATEs seguidos na quantidade do item 2 =====
-- rodar os 3 juntos, sem intervalo
UPDATE SalesLT.SalesOrderDetail SET OrderQty = 10 WHERE SalesOrderID = <pedido> AND ProductID = 707;
UPDATE SalesLT.SalesOrderDetail SET OrderQty = 12 WHERE SalesOrderID = <pedido> AND ProductID = 707;
UPDATE SalesLT.SalesOrderDetail SET OrderQty = 7 WHERE SalesOrderID = <pedido> AND ProductID = 707;

-- ===== CENÁRIO 3: DELETE do item 1 =====
DELETE FROM SalesLT.SalesOrderDetail WHERE SalesOrderID = <pedido> AND ProductID = 680;