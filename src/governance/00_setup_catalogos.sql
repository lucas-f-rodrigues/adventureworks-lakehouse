create catalog if not exists adw_dev managed location 'abfss://unity-catalog@<managed_location_dev>.dfs.core.windows.net/adw_dev'
comment 'Ambiente de desenvolvimento do projeto AdventureWorks Lakehouse';

create schema if not exists adw_dev.ingestion_staging comment 'Staging interno do Gateway do Lakeflow Connect (não é camada do medallion)';
create schema if not exists adw_dev.bronze comment 'Dados brutos, como chegaram da origem (ERP e marketplace)';
create schema if not exists adw_dev.silver comment 'Dados limpos, padronizados e validados';
create schema if not exists adw_dev.gold comment 'Tabelas de negócio para o dashboard de vendas';

create volume if not exists adw_dev.bronze.landing comment 'Volume da camada de ingestão.';

create catalog if not exists adw_prod managed location 'abfss://unity-catalog@<managed_location_prod>.dfs.core.windows.net/adw_prod'
comment 'Ambiente de produção do projeto AdventureWorks Lakehouse';

create schema if not exists adw_prod.ingestion_staging comment 'Staging interno do Gateway do Lakeflow Connect (não é camada do medallion)';
create schema if not exists adw_prod.bronze comment 'Dados brutos, como chegaram da origem (ERP e marketplace)';
create schema if not exists adw_prod.silver comment 'Dados limpos, padronizados e validados';
create schema if not exists adw_prod.gold comment 'Tabelas de negócio para o dashboard de vendas';

create volume if not exists adw_prod.bronze.landing comment 'Volume da camada de ingestão.';