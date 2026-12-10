# Projeto AdventureWorks Lakehouse

Projeto de estudo e portfólio: lakehouse de vendas no Azure Databricks, com dois canais
(ERP no Azure SQL via Lakeflow Connect e marketplace em JSON via Auto Loader),
medallion (bronze, silver, gold), Lakeflow Declarative Pipelines, Jobs,
Databricks Asset Bundles (targets dev e prod) e governança com Unity Catalog.

Detalhes do meu ambiente (workspace, IDs, nomes de recursos) estão em um arquivo local
que NÃO vai para o Git:
@docs/ambiente.local.md

## Como quero que você trabalhe comigo

- O objetivo é APRENDER. Explique o porquê de cada decisão e as alternativas.
- Não escreva arquivos inteiros sem eu pedir. Prefira: explicar o conceito, mostrar um
  trecho curto de exemplo e revisar o código que EU escrevi.
- Quando eu pedir código pronto, comente as linhas importantes e me faça explicar de volta.
- Responda em português; termos técnicos em inglês.

## Custo (muito importante)

- Sou sensível a custo. Antes de qualquer comando que crie ou ligue compute, AVISE o custo
  e espere minha confirmação.
- Padrão: serverless em tudo. Pipelines sempre em modo triggered, nunca continuous.
- O Gateway do Lakeflow Connect é compute clássico contínuo e caro: só ligamos com um
  roteiro de teste pronto, e ele é PARADO (não deletado) na mesma sessão (máximo 1 hora
  ligado). Parar preserva a posição no Change Tracking (retenção de 30 dias) e o histórico SCD2.
- Enquanto o Gateway estiver ligado, avise no topo de cada resposta e lembre de pará-lo
  antes de encerrar.
- Ao fim de cada sessão, lembre o checklist: Gateway parado e nenhuma VM do Gateway no
  portal do Azure, nenhum pipeline continuous, SQL Warehouse com auto stop curto, nenhum
  cluster all-purpose ligado.

## Segurança (repositório público)

- Nunca coloque no código ou no Git: URL do workspace, IDs de connection ou pipeline,
  nomes de Service Principal, tokens ou secrets.
- Esses valores vão para variáveis do bundle, secret scopes ou arquivos locais ignorados.
- Antes de qualquer commit, confira o diff procurando dados sensíveis.

## Ambiente local

- Windows + PowerShell: variáveis com $env:VAR (não export).
- JSON para a CLI sempre em arquivo: --json "@arquivo.json" (JSON inline quebra no PowerShell).
- Databricks CLI com profile "dev".

## Convenções do projeto

- Catálogos: adw_dev e adw_prod, cada um com os schemas bronze, silver, gold e
  ingestion_staging, e o Volume bronze.landing.
- ingestion_staging guarda só o staging do Gateway do Lakeflow Connect (Volume criado e
  gerenciado pelo próprio Gateway). Não é camada do medallion: não recebe dados de negócio.
- Estrutura: databricks.yml, resources/, src/ingestion, src/pipeline, src/quality,
  src/governance, labs/, docs/.
- Toda decisão importante e todo problema resolvido vão para docs/diario_de_decisoes.md.
