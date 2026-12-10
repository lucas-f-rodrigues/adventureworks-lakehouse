# Roteiro da sessão do Gateway (Módulo 2)

Objetivo: ingerir o SalesLT no `adw_dev.bronze` com SCD2 e **parar o Gateway** no fim.
Tempo máximo com o Gateway ligado: **60 min**. Custo estimado: **~US$ 1,20 a 2,00 por hora**.

**Regras da sessão**
- Rodar tudo no **mesmo terminal PowerShell**: as variáveis `$gw` e `$ing` só existem nele.
- Qualquer coisa inesperada: **primeiro parar o Gateway** (passo 6), depois investigar.
- Aos **45 min**, se não terminou, parar mesmo assim.

---

## 0. Antes de ligar (sem custo)

- [ ] Quota da família **Ddsv6** com uso **0 de 10** (portal → Assinaturas → Uso + cotas)
- [ ] Nenhum cluster ligado: `databricks clusters list --profile dev`
- [ ] Os dois `.local.json` validados (só o `<gateway_pipeline_id>` ainda como placeholder)
- [ ] Anotar a **hora de início**: ____

## 1. Criar o Gateway ⏱️ (o relógio começa aqui)

```powershell
$gw = (databricks pipelines create --json "@src/ingestion/lakeflow_connect/gateway.local.json" --profile dev -o json | ConvertFrom-Json).pipeline_id
$gw   # deve imprimir um ID
```

## 2. Conferir se ele está subindo com a VM certa

```powershell
databricks pipelines get $gw --profile dev -o json | ConvertFrom-Json | Select-Object state, @{n='clusters';e={$_.spec.clusters | ConvertTo-Json -Compress}}
databricks api get "/api/2.0/pipelines/$gw/events?max_results=20" --profile dev
```

- **Esperado:** estado `RUNNING` (ou subindo) e VMs `D8ds_v6` + `D2ds_v6`.
- **Se o estado for `IDLE`:** iniciar com `databricks pipelines start-update $gw --profile dev`.
- 🛑 **Abortar (passo 6)** se aparecer erro de *node type*, *quota* ou *permissão*.
- O cluster leva de **5 a 10 min** para subir. Repetir o `get` até `RUNNING`.

## 3. Criar e rodar o pipeline de ingestão

```powershell
$f = (Resolve-Path src/ingestion/lakeflow_connect/ingestion.local.json).Path
[IO.File]::WriteAllText($f, ((Get-Content $f -Raw) -replace '<gateway_pipeline_id>', $gw))   # grava sem BOM
$ing = (databricks pipelines create --json "@src/ingestion/lakeflow_connect/ingestion.local.json" --profile dev -o json | ConvertFrom-Json).pipeline_id
databricks pipelines start-update $ing --profile dev
```

Acompanhar até o update terminar (`COMPLETED`):

```powershell
databricks pipelines get $ing --profile dev -o json | ConvertFrom-Json | Select-Object state, @{n='ultimo';e={$_.latest_updates[0].state}}
```

🛑 Se falhar com erro de **validação do setup**, ler a mensagem em `databricks api get "/api/2.0/pipelines/$ing/events?max_results=20" --profile dev` e parar o Gateway.

## 4. Conferir o bronze

No SQL Editor (Serverless Starter Warehouse, auto stop de 10 min, centavos):

```sql
SHOW TABLES IN adw_dev.bronze;                      -- esperado: as 10 tabelas do SalesLT
SELECT COUNT(*) FROM adw_dev.bronze.customer;       -- deve bater com a origem
DESCRIBE adw_dev.bronze.customer;                   -- conferir as colunas __START_AT e __END_AT (SCD2)
```

## 5. (Opcional, só se sobrar tempo) Teste rápido de SCD2

1. No Azure SQL, alterar **um** campo de **um** cliente (anotar qual).
2. Esperar **2 a 3 min** (o Gateway precisa ler a mudança).
3. `databricks pipelines start-update $ing --profile dev` e esperar o `COMPLETED`.
4. Consultar o cliente no bronze: devem existir **2 linhas** (antiga com `__END_AT` preenchido e nova com `__END_AT` nulo).

## 6. PARAR o Gateway ⏱️ (o relógio para aqui)

```powershell
databricks pipelines stop $gw --profile dev
databricks pipelines list-pipelines --profile dev -o json | ConvertFrom-Json | ForEach-Object { $_ } | Select-Object name, state
```

- [ ] `gateway_adw_dev_sqlserver` em **`IDLE`**
- [ ] Portal do Azure: grupo de recursos gerenciado do Databricks **sem VMs**
- [ ] Quota Ddsv6 de volta a **0 em uso**
- [ ] Anotar a **hora de fim**: ____

## 7. Depois da sessão (sem custo)

- [ ] Guardar os IDs de `$gw` e `$ing` em `docs/ambiente.local.md` (**nunca** no Git)
- [ ] Voltar o placeholder `<gateway_pipeline_id>` só no template, se ele tiver sido alterado
- [ ] Entrada no diário: o que funcionou, o que falhou e o tempo ligado
- [ ] Em 48 h: comparar o custo real no Cost Management com a estimativa
