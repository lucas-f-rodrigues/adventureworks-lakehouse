CREATE TABLE IF NOT EXISTS adw_dev.gold.metas_vendas(
  ano          INT,
  mes          INT,
  canal_id     INT,
  meta_receita DECIMAL(12,2),
  atualizado_em TIMESTAMP
);

INSERT INTO adw_dev.gold.metas_vendas (ano, mes, canal_id, meta_receita, atualizado_em)
VALUES
    (2026, 10, 1, 8000.00, current_timestamp()),
    (2026, 10, 2, 9700.00, current_timestamp()),
    (2026, 11, 1, 10000.00, current_timestamp()),
    (2026, 11, 2, 12000.00, current_timestamp()),
    (2026, 12, 1, 13300.00, current_timestamp()),
    (2026, 12, 2, 15300.00, current_timestamp());

CREATE OR REPLACE TEMP VIEW metas_revisadas AS
SELECT * FROM VALUES
  (2026, 11, 1, 10299.00),   -- uma meta que JÁ existe, com valor novo
  (2027, 1, 2, 11400.00)    -- uma meta de um mês que NÃO existe ainda
AS t(ano, mes, canal_id, meta_receita);

MERGE INTO adw_dev.gold.metas_vendas as alvo
USING metas_revisadas as origem
ON alvo.ano = origem.ano and alvo.mes = origem.mes and alvo.canal_id = origem.canal_id
WHEN MATCHED THEN UPDATE SET
    alvo.meta_receita = origem.meta_receita,       
    alvo.atualizado_em = current_timestamp()
WHEN NOT MATCHED THEN INSERT (ano, mes, canal_id, meta_receita, atualizado_em)
    VALUES (origem.ano, origem.mes, origem.canal_id, origem.meta_receita, current_timestamp());



SELECT * FROM adw_dev.gold.metas_vendas VERSION AS OF 1
WHERE ano = 2026 and mes = 11 and canal_id = 1;

UPDATE adw_dev.gold.metas_vendas SET meta_receita = 0;

RESTORE TABLE adw_dev.gold.metas_vendas TO VERSION AS OF 3;
