# Roteiro do Módulo 5: CDC com o Gateway ligado

Objetivo: provar o ciclo completo de uma mudança na origem (INSERT, UPDATE e DELETE no Azure SQL)
até a gold, e mostrar o limite do Change Tracking.
Tempo máximo com o Gateway ligado: **60 min**. Custo estimado da sessão: **~R$ 10 a 15**
(Gateway ~R$ 7 a 12/h + ingestões e pipeline).

**Prazo:** antes de **~08/01/2027** (30 dias de retenção do CT, contados da parada de 09/12).

**Regras da sessão**
- Rodar tudo no **mesmo terminal PowerShell**: as variáveis `$gw` e `$ing` só existem nele.
- Qualquer coisa inesperada: **primeiro parar o Gateway** (passo B7), depois investigar.
- Aos **50 min** (alarme no celular), parar mesmo que não tenha terminado.
- Com o Gateway ligado, só capturar mudanças. Prints, pipeline da silver/gold e conferência ficam para a Fase C.

**Scripts**
- `labs/modulo5_origem.sql`: os 3 cenários em T-SQL (rodar no Query editor do portal do Azure).
- `labs/modulo5_conferencia.sql`: as consultas de conferência com os valores esperados.

---

## Fase A: preparação (Gateway parado, sem custo)

- [x] A1. Cenários: INSERT de um pedido de 2026 com 3 itens; 3 UPDATEs seguidos no 707; DELETE do 680
- [x] A2. Pedidos novos em 2026; a `data_analise` desloca só os pedidos do ERP até 2008
- [x] A3. Post: CT × CDC, com o cenário dos 3 UPDATEs como prova
- [x] A4. `labs/modulo5_origem.sql`
- [x] A5. `labs/modulo5_conferencia.sql`
- [x] A6. Valores esperados escritos na conferência

### Pré-voo (no dia, antes de ligar)

- [ ] A7. Secret do SP válido (vence em 16/02/2027)
- [ ] A8. Definir `$gw` e `$ing` (valores em `docs/ambiente.local.md`) e conferir os dois em `IDLE`:

```powershell
databricks pipelines get $gw  --profile dev -o json | ConvertFrom-Json | Select-Object name, state
databricks pipelines get $ing --profile dev -o json | ConvertFrom-Json | Select-Object name, state
```

- [ ] A9. Quota Ddsv6 com **0 de 10** em uso e nenhum cluster ligado: `databricks clusters list --profile dev`
- [ ] A10. Query editor do Azure SQL aberto, com o `modulo5_origem.sql` colado
- [ ] A11. Alarme de **50 min** pronto

---

## Fase B: sessão do Gateway (máximo 60 min)

### B1. Ligar o Gateway ⏱️ (o relógio começa aqui)

```powershell
databricks pipelines start-update $gw --profile dev
```

Hora de início: ____

### B2. Esperar o `RUNNING` (~11 min de subida das VMs)

```powershell
databricks pipelines get $gw --profile dev -o json | ConvertFrom-Json | Select-Object state, @{n='ultimo';e={$_.latest_updates[0].state}}
```

- Repetir a cada 2 ou 3 minutos. Esperado: `WAITING_FOR_RESOURCES` → `RUNNING`.
- 🛑 Erro de *node type*, *quota*, *permissão* ou *autenticação*: ir direto para o **B7**.

### B3. Rodada 1: cenário 1 (INSERT)

1. Rodar o bloco do **cenário 1 inteiro, de uma vez** (o `DECLARE` e os dois INSERTs no mesmo lote).
2. **Anotar o número do pedido:** ____ e trocar `<pedido>` por ele nos dois arquivos.
3. Esperar **3 min** (o Gateway precisa ler a mudança).
4. Rodar a ingestão e esperar o `COMPLETED`:

```powershell
databricks pipelines start-update $ing --profile dev
databricks pipelines get $ing --profile dev -o json | ConvertFrom-Json | Select-Object state, @{n='ultimo';e={$_.latest_updates[0].state}}
```

### B4. Checar a rodada 1 na bronze (SQL Editor)

Rodar só a primeira consulta da conferência. Esperado **agora**: 3 linhas abertas (680, 706 e 707 com `OrderQty` 2).

⚠️ **Não seguir para a rodada 2 sem ver o 707 com quantidade 2 na bronze.** Se o INSERT e os UPDATEs
caírem na mesma leitura do Gateway, a versão original nunca existe no lakehouse, e o teste do SCD2 perde o "antes".

### B5. Rodada 2: cenários 2 e 3 (UPDATEs e DELETE)

1. Antes, um `SELECT` com o mesmo `WHERE` de cada comando: cada um deve devolver **1 linha**.
2. Rodar os **3 UPDATEs juntos** e, em seguida, o **DELETE**.
3. Esperar **3 min** e rodar a ingestão de novo (mesmos comandos do B3, passo 4).

### B6. Checar a rodada 2 na bronze

Primeira consulta da conferência. Esperado: 4 linhas (680 fechada; 706 aberta; 707 com a versão de
quantidade 2 fechada e a de quantidade 7 aberta).

### B7. PARAR o Gateway ⏱️ (o relógio para aqui)

```powershell
databricks pipelines stop $gw --profile dev
databricks pipelines get $gw --profile dev -o json | ConvertFrom-Json | Select-Object name, state
```

- [ ] Gateway em **`IDLE`** (parado, **nunca** deletado)
- [ ] Portal do Azure: grupo de recursos gerenciado do Databricks **sem VMs**
- [ ] Quota Ddsv6 de volta a **0 em uso**
- [ ] Hora de fim: ____

---

## Fase C: depois (Gateway parado)

- [ ] C1. Deploy (leva a regra nova da `data_analise`) e uma execução da silver/gold pelo Job:

```powershell
databricks bundle deploy -t dev; if ($?) { databricks bundle run -t dev job_ingestao_marketplace --only atualizar_silver }
```

- [ ] C2. Rodar o `modulo5_conferencia.sql` inteiro e comparar com os valores esperados
- [ ] C3. Relatório de qualidade: os itens novos passaram na `valor_confere`?
- [ ] C4. Prints para o post (esconder URL, IDs, o prefixo `[dev <usuário>]` e o nome do workspace)
- [ ] C5. Em 24 a 48 h: custo real no Cost Management

## Fase D: registro e post

- [ ] D1. Diário: linha do tempo, resultados e custo
- [ ] D2. Notion: anotações do módulo e perguntas de revisão
- [ ] D3. Post no LinkedIn: a vida de um pedido (nasce, muda, perde um item) e o limite do CT
- [ ] D4. Commit dos scripts e do diário, conferindo o diff
- [ ] D5. Checklist de fim de sessão: Gateway parado e sem VM, nenhum pipeline continuous,
  SQL Warehouse com auto stop curto, nenhum cluster all-purpose ligado
