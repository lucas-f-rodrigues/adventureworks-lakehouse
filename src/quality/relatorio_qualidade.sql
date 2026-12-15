WITH expectativas AS (
  SELECT
    timestamp,
    origin.update_id,                       -- cada execução do pipeline tem um update_id
    explode(from_json(
      details:flow_progress.data_quality.expectations,
      'array<struct<name: string, dataset: string, passed_records: bigint, failed_records: bigint>>'
    )) AS e
  FROM event_log(TABLE(adw_dev.silver.pedidos_erp))   -- qualquer tabela do pipeline serve: o log é do pipeline inteiro
  WHERE event_type = 'flow_progress'
    AND details:flow_progress.data_quality.expectations is not null      -- só eventos que tenham expectations            
)
SELECT
  update_id,
  min(timestamp)          AS executado_em,
  e.dataset        AS tabela,
  e.name           AS expectation,
  sum(e.passed_records)   AS passaram,
  sum(e.failed_records)   AS falharam,
  round( try_divide(falharam, falharam + passaram) * 100, 2 )  AS pct_falha   
FROM expectativas
GROUP BY update_id, e.dataset, e.name
ORDER BY executado_em DESC, tabela, expectation;