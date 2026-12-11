-- Databricks notebook source
-- MAGIC %md
-- MAGIC # Lab: comparação de formas de ingestão (Módulo 2)
-- MAGIC
-- MAGIC Os mesmos arquivos de pedidos do marketplace, lidos de formas diferentes:
-- MAGIC `read_files`, COPY INTO, Auto Loader (em `src/ingestion/autoloader_pedidos.py`) e Lakehouse Federation.
-- MAGIC A pergunta central: **onde mora o "já li esse arquivo"** de cada uma.

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## 1. `read_files`: leitura na hora, sem estado
-- MAGIC Relê **todos** os arquivos a cada consulta. Percorre as subpastas sozinho.
-- MAGIC Resultado: 404 linhas, sempre as mesmas a cada reexecução (igual à tabela do Auto Loader).

-- COMMAND ----------

SELECT count(*) FROM read_files(
  '/Volumes/adw_dev/bronze/landing/marketplace/pedidos',
  format => 'json'
);

-- COMMAND ----------

-- Comparação: a tabela carregada pelo Auto Loader
SELECT * FROM adw_dev.bronze.pedidos_marketplace_raw;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## 2. COPY INTO: carga em lote, idempotente
-- MAGIC - A tabela de destino precisa existir; pode ser criada vazia, e o `mergeSchema` cria as colunas.
-- MAGIC - **Não** entra nas subpastas sozinho: sem o `PATTERN`, falha com `COPY_INTO_SOURCE_SCHEMA_INFERENCE_FAILED`.
-- MAGIC - Resultado: 1ª execução, 404 linhas; 2ª execução, 0 (controle **por arquivo**, não por registro).

-- COMMAND ----------

CREATE TABLE IF NOT EXISTS adw_dev.bronze.pedidos_copy_into;

COPY INTO adw_dev.bronze.pedidos_copy_into
FROM '/Volumes/adw_dev/bronze/landing/marketplace/pedidos/'
FILEFORMAT = JSON
PATTERN = '*/*.json'                     -- um nível de subpasta (a data) e qualquer .json dentro dela
FORMAT_OPTIONS ('inferSchema' = 'true')
COPY_OPTIONS ('mergeSchema' = 'true');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## 3. Lakehouse Federation: consulta na origem, sem copiar
-- MAGIC - Reaproveita a connection do Lakeflow Connect; o foreign catalog é só metadado.
-- MAGIC - Cada consulta (e a navegação no Catalog Explorer) **acorda o Azure SQL serverless**.
-- MAGIC - Mostra só o **estado atual** da origem: o cliente 1 aparece com o telefone novo, sem o histórico do SCD2.
-- MAGIC - Os valores reais dos placeholders ficam no `docs/ambiente.local.md` (fora do Git).

-- COMMAND ----------

CREATE FOREIGN CATALOG IF NOT EXISTS federation_adw_dev_sqlserver   -- convenção <tipo>_<projeto>_<ambiente>_<origem>
USING CONNECTION <connection_name>                                  -- a connection do Lakeflow Connect
OPTIONS (database '<source_catalog>');                              -- o nome do banco no Azure SQL

-- COMMAND ----------

SELECT CustomerID, FirstName, Phone
FROM federation_adw_dev_sqlserver.saleslt.customer
WHERE CustomerID = 1;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Limpeza
-- MAGIC Apagar o foreign catalog não afeta a connection nem os dados da origem.

-- COMMAND ----------

DROP CATALOG IF EXISTS federation_adw_dev_sqlserver;

-- COMMAND ----------

-- Tabela do COPY INTO: era só do lab, não faz parte do pipeline
DROP TABLE IF EXISTS adw_dev.bronze.pedidos_copy_into;
