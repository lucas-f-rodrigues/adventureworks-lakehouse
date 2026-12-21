# Diário de decisões

Registro das decisões técnicas e dos problemas resolvidos ao longo do projeto.
Cada entrada traz o contexto, a decisão, as alternativas consideradas e o porquê.

> Repositório público: nenhum valor de ambiente (URL do workspace, nomes de servidor,
> IDs, nomes de Service Principal, IPs) é registrado aqui.

---

## Módulo 1 — Fundação

### 04/12/2026 — Volume `landing` como managed
- **Decisão:** o Volume `bronze.landing` é managed, não external.
- **Por quê:** o produtor dos arquivos (o script gerador de pedidos) roda dentro do Databricks, então não há sistema externo que precise escrever num caminho de storage próprio.

### 07/12/2026 — Bundle escrito à mão, sem `databricks bundle init`
- **Decisão:** `databricks.yaml` e `resources/` escritos do zero.
- **Alternativa:** gerar o esqueleto com `bundle init default-python` e limpar.
- **Por quê:** objetivo de aprendizado; o init é só um gerador de arquivos e não cria estado no workspace.

### 07/12/2026 — Workspace via profile da CLI, não `host` no YAML
- **Decisão:** cada target usa `workspace.profile` (`dev` / `prod`); a URL fica só no `~/.databrickscfg`.
- **Alternativa:** `workspace.host` no YAML ou variável de ambiente `DATABRICKS_HOST`.
- **Por quê:** repositório público; a URL do workspace não pode ir para o Git.

### 07/12/2026 — Valores sensíveis do bundle por variável sem default
- **Decisão:** IDs como o do Service Principal de prod são variáveis **sem default**; o valor real vem de `.databricks/bundle/<target>/variable-overrides.json` (pasta já no `.gitignore`).
- **Alternativas:** `lookup` (exigiria o nome do SP no código); `--var` ou `BUNDLE_VAR_*` (também válidos, mas fáceis de esquecer).
- **Por quê:** sem default, o `validate` falha cedo se o valor faltar (fail fast).
- **Problema resolvido:** variável sem default é obrigatória em **todos** os targets, inclusive nos que não a usam. O target `dev` recebe um valor fictício só para satisfazer a validação.

### 07/12/2026 — `root_path` de prod em `/Workspace/Shared` (provisório)
- **Contexto:** o `validate -t prod` avisa que `/Workspace/Shared` é gravável por todos os usuários.
- **Decisão:** aceitar o aviso por enquanto (workspace de uso individual).
- **Pendência:** no CI/CD (Módulo 8), com o deploy feito pelo Service Principal, mover para `/Workspace/Users/${workspace.current_user.userName}/.bundle/...`, que fica restrito ao SP e aos admins.

### 07/12/2026 — Job de smoke test em serverless
- **Decisão:** `hello_job` com `spark_python_task` em serverless, só para validar o ciclo `validate → deploy → run`.
- **Problemas resolvidos:**
  - script Python em serverless exige o bloco `environments` no nível do job, referenciado na task por `environment_key`;
  - caminhos em `resources/*.yml` são relativos ao próprio YAML (`../src/hello.py`);
  - `bundle run` usa a **chave** do recurso, não o `name`.

---

## Módulo 2 — Ingestão

### 07/12/2026 — Preparar tudo antes de ligar o Gateway
- **Decisão:** o Gateway do Lakeflow Connect só é ligado quando todas as etapas que não dependem dele estiverem prontas e verificadas (origem, rede, connection, JSONs, roteiro da sessão).
- **Por quê:** o Gateway é compute clássico contínuo; cada problema descoberto com ele ligado custa dinheiro.

### 07/12/2026 — Parar o Gateway em vez de deletar
- **Decisão:** ao fim de cada sessão o Gateway é **parado**, não deletado. Enquanto estiver ligado, o aviso aparece em toda resposta, com lembrete para pará-lo.
- **Alternativa:** deletar o Gateway (regra original do projeto).
- **Por quê:** parar desprovisiona a VM (sem custo de compute) e preserva a posição de leitura no Change Tracking. Um Gateway novo começaria do zero e forçaria full refresh, perdendo o histórico SCD2 que o Módulo 5 quer demonstrar.
- **Risco aceito:** ligar por engano e esquecer. Mitigação: checklist de fim de sessão e alerta de orçamento no Azure.

### 07/12/2026 — Retenção do Change Tracking em 30 dias
- **Decisão:** `CHANGE_RETENTION` de 2 para 30 dias, com `AUTO_CLEANUP` ligado.
- **Por quê:** a documentação orienta usar o maior tempo em que o Gateway pode ficar parado. Entre os Módulos 2 e 5 são cerca de 3 semanas; passado o prazo de retenção, o full refresh é obrigatório e o histórico SCD2 se perde.
- **Custo:** tabelas internas do CT um pouco maiores; desprezível nesse banco.

### 07/12/2026 — Desligar o CDC nativo e usar só Change Tracking
- **Contexto:** o CDC estava habilitado no banco (8 tabelas) por um projeto antigo, em paralelo com o CT.
- **Decisão:** `sys.sp_cdc_disable_db`; manter apenas o CT.
- **Por quê:** todas as tabelas do SalesLT têm primary key, então o CT é suficiente e mais leve. Dois mecanismos ligados geram overhead e confundem o diagnóstico.

### 07/12/2026 — Script de utilidades do Lakeflow Connect: upgrade de 1.5 para 1.7
- **Decisão:** reinstalar o script oficial na versão 1.7, sem nenhuma alteração.
- **Por quê:** a versão do banco estava defasada em relação à documentação; o upgrade não exige full refresh.
- **Problemas resolvidos:**
  - na 1.7 a função de versão é `dbo.lakeflowUtilityVersion()`, sem sufixo; consultar `..._1_7()` dá erro mesmo com o upgrade feito;
  - a tabela de auditoria `_1_5` não é migrada pelo script principal, só pelo `lakeflowSetupChangeTracking`.
- **Aprendizado:** ler o script antes de rodar revelou comportamentos que a documentação não deixava claros.

### 07/12/2026 → revisada em 09/12/2026 — Captura de DDL: ligada e depois removida
- **07/12:** setup rodado com `@CreateDdlSupportingObjects = 1` (tabela de auditoria e trigger `FOR ALTER_TABLE` migrados de 1.5 para 1.7), supondo que eles eram necessários para a evolução de schema sem full refresh.
- **09/12, correção após ler a documentação atual:** na 1.7 esses objetos *"are no longer required for automatic schema evolution and are off by default"*. O valor precisa bater com a configuração do pipeline, mas a documentação não diz qual campo do pipeline corresponde a ele.
- **Decisão:** `EXEC dbo.lakeflowSetupChangeTracking @Mode = 'CLEANUP'`, voltando ao padrão documentado. O CT das tabelas, as permissões e a retenção não são afetados.
- **Por quê:** os objetos não trazem benefício documentado na 1.7 e criavam o risco de a validação falhar com o Gateway ligado.
- **Aprendizado:**
  - **registrar** uma mudança de schema não é o mesmo que o conector conseguir **aplicá-la**;
  - suportado sem full refresh: coluna nova e coluna removida;
  - exigem full refresh em qualquer cenário: mudança de tipo e renomeação de coluna;
  - antes da 1.7, o registro (com a posição no CT) era o que permitia aplicar coluna nova e removida na ordem certa.

### 09/12/2026 — SCD tipo 2 com Change Tracking
- **Decisão:** `scd_type: SCD_TYPE_2` no nível do pipeline, valendo para todas as tabelas do SalesLT.
- **Ressalva da documentação:** *"With CT, changes between reads aren't kept; use CDC for complete history."* O CT informa só que a linha mudou, e o Gateway lê o valor atual. Várias mudanças entre duas leituras do Gateway viram uma só versão. O valor anterior (já no bronze) e o atual são preservados; os intermediários se perdem.
- **Consequência para o Módulo 5:** fazer as alterações na origem com o Gateway **ligado** e com alguns minutos entre elas. Mudanças feitas com o Gateway parado chegam como uma única versão.
- **Quando usar CDC em vez de CT:** quando toda versão intermediária importa (por exemplo, auditoria financeira), aceitando mais carga no banco de origem.

### 07/12/2026 — Escopo `SCHEMAS:SalesLT` no setup e nas permissões
- **Decisão:** `lakeflowSetupChangeTracking` e `lakeflowFixPermissions` com `@Tables = 'SCHEMAS:SalesLT'`.
- **Alternativa:** `ALL`, que incluiria as tabelas do `dbo` (BuildVersion, ErrorLog e objetos do Lakeflow).
- **Por quê:** menor privilégio; o escopo da configuração é igual ao escopo da ingestão.
- **Também descartado:** `db_datareader` para o SP, sugerido pelo script, porque dá leitura no banco inteiro.
- **Problema evitado:** um nome sem schema (`'Address'`) é interpretado como `dbo.Address` e não processa nada, sem erro.
- **Procedimento para tabela nova:** o escopo é resolvido na hora da execução. Uma tabela criada depois exige rodar os dois procedures de novo e incluí-la no pipeline.

### 07/12/2026 — Rede: acesso do Gateway pela exceção de serviços do Azure
- **Decisão:** manter o acesso público restrito a redes selecionadas, com a exceção "Permitir que serviços e recursos do Azure acessem este servidor".
- **Alternativas:** regra de firewall com IP de saída fixo do workspace (NAT gateway) ou private endpoint.
- **Por quê:** custo zero num projeto de estudo. A exceção libera qualquer recurso do Azure (inclusive de outros clientes), ainda exigindo autenticação. Em produção, o caminho seria private endpoint.

### 07/12/2026 — Staging do Gateway num schema próprio: `ingestion_staging`
- **Decisão:** o Gateway grava o staging em `adw_<env>.ingestion_staging`; o Volume dentro dele é criado e gerenciado pelo próprio Gateway.
- **Alternativas:** schema `bronze` (comum na documentação); reaproveitar o Volume `bronze.landing` (descartado de cara).
- **Por quê:**
  - o bronze fica só com dados de negócio, e os grants do Módulo 7 não expõem os arquivos internos do Gateway;
  - o `landing` é a origem do Auto Loader: arquivos do Gateway ali seriam lidos como pedidos do marketplace;
  - os dois Volumes têm donos e ciclos de vida diferentes.
- **Consequência:** a convenção de schemas passa a ser `bronze`, `silver`, `gold` e `ingestion_staging`.

### 07/12/2026 — Problema: Gateway antigo ligado em loop de falhas
- **Achado:** no checklist de fim de sessão, o Gateway do projeto anterior (staging em `prod_cdc.bronze`) estava em modo contínuo e `RUNNING`. Ele falhava e reiniciava a cada ~10 minutos desde pelo menos 27/10/2026 (mais de 6.000 tentativas; o histórico vai além disso).
- **Ação:** Gateway parado com `databricks pipelines stop`; estado confirmado como `IDLE`. Nada foi apagado.
- **Causa (08/12):** `Failed to create a pipeline cluster: Node type Standard_D2s_v7 is not supported`. O Gateway antigo tinha cluster fixo (worker `D2s_v7` + driver `D8s_v7`), e o tipo de worker não é aceito no workspace.
- **Custo:** desprezível. O cluster nunca chegava a ser criado (sem VM), o que bate com a análise de custo do Azure, que mostrou só o banco.
- **Lição para o Gateway novo:** o tipo de VM precisa estar na lista `databricks clusters list-node-types` **e** ter quota na assinatura (item C1).
- **Pendência:** decidir se o Gateway antigo e o pipeline `prod_cdc` serão removidos, conferindo antes se a remoção apaga as tabelas.
- **Aprendizado:** um pipeline contínuo que falha não fica parado, ele reinicia sozinho. O checklist de custo precisa verificar o **estado** dos pipelines pela CLI, não só lembrar do que foi ligado na sessão.

### 08/12/2026 — VM do Gateway: família Ddsv6 (driver 8 vCPUs + 1 worker de 2 vCPUs)
- **Decisão:** driver `Standard_D8ds_v6` e um worker `Standard_D2ds_v6`, declarados no bloco `clusters` do JSON do Gateway.
- **Restrições:**
  - a documentação pede driver com no mínimo 8 vCPUs e o menor worker possível;
  - a assinatura tem 10 vCPUs regionais, todos disponíveis na família Ddsv6;
  - o tipo precisa constar em `databricks clusters list-node-types`.
- **Alternativas:** família Dadsv6 (AMD, geralmente mais barata, mas sem quota confirmada); driver Dsv7 com worker v6 (exigiria quota em duas famílias); zero workers (não documentado para o Gateway, arriscado testar com a VM ligada).
- **Consequência:** durante a sessão, a quota de compute clássico fica 100% ocupada. O serverless não é afetado, porque não consome quota da assinatura.
- **Custo estimado (preços públicos de 08/12/2026, East US):**
  - VMs: US$ 0,62/h (driver 0,498 + worker 0,125);
  - DBUs: cerca de 2 a 2,5 DBU/h a US$ 0,30–0,54/DBU;
  - total de **~US$ 1,20 a 2,00 por hora** (~R$ 7 a 12), com o boot da VM incluído no tempo cobrado.
  - Comparar com o valor real no Cost Management 24 a 48 horas depois da sessão.
- **Regiões diferentes:** o workspace está em East US e o banco em West US 2. Há cobrança de transferência entre regiões e mais latência, ambas desprezíveis para o volume do SalesLT. Em produção, origem e workspace ficariam na mesma região.

### 09/12/2026 — Convenção de nomes: `<tipo>_<projeto>_<ambiente>_<origem>`
- **Decisão:** Gateway `gateway_adw_dev_sqlserver`; o pipeline de ingestão segue o par `ingestion_adw_dev_sqlserver`.
- **Alternativa descartada:** `adventureworks_lakehouse`, que não diz o tipo nem o ambiente e colide com o nome do bundle.
- **Por quê:**
  - reconhecer de relance o que está ligado (e cobrando);
  - agrupar por tipo na ordenação;
  - escalar para prod sem ambiguidade.
- **Aprendizado:** nome de exibição não liga nada. Peças se conectam por chave ou ID explícito (`environment_key`, `connection_id`, `ingestion_gateway_id`).

### 09/12/2026 — Sessão do Gateway: ingestão do SalesLT concluída
- **Tempo ligado:** Gateway criado às 21:55 e parado às 22:21 (~26 min). Custo estimado: ~US$ 0,50 a 0,90. Conferir o real no Cost Management em 48 h.
- **Linha do tempo:**
  - as VMs (`D8ds_v6` + `D2ds_v6`) levaram **~11 min** em `WAITING_FOR_RESOURCES`;
  - o Gateway conectou via TLS e encontrou as tabelas em segundos;
  - o snapshot inicial (pipeline serverless) levou ~2 min;
  - as **10 tabelas do SalesLT** chegaram em `adw_dev.bronze` como streaming tables, sem nenhum WARN ou ERROR.
- **Teste de SCD2:** o telefone de um cliente foi alterado na origem e, após ~3 min, uma segunda execução da ingestão gerou 2 linhas: a antiga com `__END_AT` preenchido e a nova com `__END_AT` nulo.
- **Problema resolvido:** o `pipelines create` falhou com `name "" is not a valid name`. A API ignora `connection_id` no `gateway_definition` e exige **`connection_name`**. A validação falhou antes de criar qualquer coisa, então não houve custo.
- **Confirmado:** o bloco `clusters` do JSON é respeitado (as VMs escolhidas foram usadas).
- **Aprendizados:**
  - `__START_AT` e `__END_AT` são structs com a **versão do CT** (`__cdc_internal_value`), não datas. `__cdc_timestamp_value` vem nulo, porque o CT não registra horário. Para vigência por data na silver, usar outra coluna (por exemplo, `ModifiedDate`);
  - o Unity Catalog grava os nomes de tabela em minúsculas; as colunas mantêm a grafia da origem;
  - a origem traz `PasswordHash` e `PasswordSalt` em `customer`: candidatos à column mask do Módulo 7.
- **Estado deixado:** o telefone do cliente 1 ficou alterado na origem (pode ser restaurado no Módulo 5, gerando nova versão).

### 07/12/2026 — Identidade da ingestão: Service Principal com OAuth M2M
- **Situação:** a connection do Unity Catalog para o SQL Server usa OAuth M2M com um Service Principal do Entra ID, que é usuário dedicado no banco, sem senha SQL.
- **Por quê:** identidade de aplicação desvinculada de pessoas, com permissões mínimas no banco.
- **Validade do client secret:** expira em 16/02/2027, pouco depois do fim previsto do projeto. Se o cronograma atrasar, renovar o secret e atualizar a connection antes de ligar o Gateway.
- **Aprendizado:** o secret fica no **Registro de aplicativo** (a definição da aplicação), não no **Aplicativo empresarial** (o Service Principal, a instância no tenant). "SP ativo" não significa "secret válido".

### 10/12/2026 — Gerador de pedidos do marketplace
- **Decisão:** notebook `src/ingestion/gerar_pedidos_marketplace.py`, rodando em serverless.
  - Lê clientes (com endereço) e produtos do bronze, só a versão vigente do SCD2 (`__END_AT IS NULL`).
  - Grava JSON Lines em `/Volumes/<catalogo>/bronze/landing/marketplace/pedidos/<data>/`.
- **Formato:**
  - `order_id` com prefixo `MKT-`, para não colidir com o `SalesOrderID` do ERP na gold;
  - `shipping_address` aninhado, para a análise por região dos dois canais;
  - `items` como lista, como Header e Detail no ERP.
- **Erros de propósito** (taxa padrão de 5%), cada um com o tratamento previsto na silver:
  - cliente inexistente ou nulo → DROP;
  - produto inexistente → DROP ou quarentena;
  - e-mail inválido → warn;
  - pedido duplicado → dedup;
  - preço em texto com vírgula → `_rescued_data`;
  - quantidade negativa → FAIL UPDATE. Fica **desligada por padrão**, porque para o pipeline inteiro.
- **Detalhes de design:**
  - um endereço por cliente via `row_number()` numa window, preferindo "Shipping", com o `AddressID` como desempate (determinístico);
  - o inner join limita o sorteio aos clientes que têm endereço;
  - `orderBy` antes do `collect()`, para a `seed` reproduzir os sorteios;
  - o horário da execução (`lote`) entra no `order_id`, para que duas execuções no mesmo dia não gerem duplicatas sem querer.
- **Primeira execução:** 202 linhas (200 pedidos + 2 duplicatas) e 14 erros injetados (7%, variação normal da amostra).
- **Observação:** a data padrão é a de hoje **em UTC**. Às 22h no Brasil (UTC-3), a pasta já sai com o dia seguinte. Isso é coerente com o `order_timestamp` em UTC.

### 10/12/2026 — Auto Loader dos pedidos: `bronze.pedidos_marketplace_raw`
- **Decisão:** notebook `src/ingestion/autoloader_pedidos.py` com `trigger(availableNow=True)`: processa os arquivos novos e desliga, o equivalente "triggered" do streaming.
- **Escolhas:**
  - `load` em `marketplace/pedidos`; as pastas de data são encontradas sozinhas, porque o Auto Loader percorre as subpastas;
  - checkpoint e `schemaLocation` em `landing/_checkpoints/<tabela>`, **um por stream** e **fora** da pasta lida;
  - `schemaHints` `items.element.unit_price DECIMAL(10,2)`, com decimal para dinheiro e `.element` para chegar no campo dentro do array;
  - colunas técnicas com prefixo `_`: `_source_file` (o caminho completo, com a pasta da data) e `_ingested_at`;
  - catálogo por widget e `awaitTermination()`, para ficar pronto para virar Job.
- **Resultado:** o preço `"1431,50"` ficou nulo em `unit_price` e o valor original foi para o `_rescued_data`. Sem o hint, a coluna seria inferida como string, e o erro passaria despercebido até a silver.
- **Problema evitado na revisão:** `cloadFiles` em vez de `cloudFiles`. O Spark **ignora opções desconhecidas sem dar erro**, então o código rodaria sem os hints e sem a inferência de tipos.

### 11/12/2026 — Testes do Auto Loader: checkpoint e evolução de schema
- **Checkpoint:** reexecutar sem arquivo novo manteve as 202 linhas. Cada arquivo entra uma única vez (exactly-once), então dá para agendar sem medo de duplicar o bronze.
- **Evolução de schema:** o gerador passou a mandar `coupon_code`. Foram duas falhas, de **duas camadas diferentes**:
  1. **Leitura:** `UNKNOWN_FIELD_EXCEPTION`. No modo padrão `addNewColumns`, o Auto Loader grava o schema novo no `schemaLocation` e para o stream, porque o schema de um stream em execução é fixo. A própria mensagem avisa: "can be fixed by an automatic retry". Em Job, isso pede **retry** configurado na task.
  2. **Escrita:** `DELTA_METADATA_MISMATCH`. A tabela Delta tem o próprio schema e recusa colunas novas por padrão.
- **Decisão:** `.option("mergeSchema", "true")` no `writeStream`. Funcionou em serverless com Unity Catalog, apesar de a mensagem citar Table ACLs e sugerir `ALTER TABLE`, que fica como alternativa se um dia isso for bloqueado.
- **Resultado:** as linhas antigas ficaram com `coupon_code` nulo e as novas, preenchido. Não foi preciso reprocessar nada.

### 11/12/2026 — Lab: comparação de formas de ingestão
- **Arquivo:** `labs/lab_comparacao_ingestao.sql`. A connection e o banco aparecem como placeholders.
- **Resultados:**
  - `read_files` → 404 linhas a cada consulta, porque não guarda estado;
  - COPY INTO → 404 linhas na primeira execução e 0 na segunda. O controle é **por arquivo** e fica no log da tabela Delta de destino;
  - Federation → o cliente 1 aparece só com o telefone atual, sem histórico.
- **Problema resolvido:** `COPY_INTO_SOURCE_SCHEMA_INFERENCE_FAILED`. O COPY INTO não entra nas subpastas sozinho; resolvido com `PATTERN = '*/*.json'`. Desligar o `emptySourceCheck` só esconderia o erro e carregaria zero linhas.
- **Conclusão:** Auto Loader para os arquivos do marketplace e Lakeflow Connect para o ERP. A Federation fica para consulta pontual, porque mostra só o estado atual e acorda o Azure SQL a cada consulta.
- **Limpeza:** o foreign catalog foi apagado, e a connection continua existindo. A tabela `bronze.pedidos_copy_into`, criada no bronze por engano, foi apagada, e o notebook original (com valores reais) foi removido da máquina.

### 14/12/2026 — Custo: notebooks interativos eram o maior gasto
- **Situação:** em 11/12, o Databricks custou R$ 19,14. Pelo medidor no Cost Management:
  - **R$ 15,50 em "Interactive Serverless Compute"**, ou seja, os notebooks;
  - R$ 3,64 em "Automated Serverless Compute", as duas execuções do pipeline;
  - nenhum custo de SQL Warehouse ou de VM. O "Standard v6" do notebook era a versão do ambiente serverless, não um cluster.
- **Causa:** a sessão serverless do notebook continua ativa enquanto ele está conectado. Numa sessão de estudo longa, com pausas, isso soma. O DBU interativo também é mais caro que o automatizado.
- **Decisões:**
  - executar ingestão por **Job do bundle** (DBU automatizado), não pelo notebook. O notebook fica para desenvolver e explorar;
  - consultas de conferência no **SQL Editor**, com um warehouse 2X-Small e auto stop de 5 min;
  - desconectar o notebook ao terminar de usá-lo.
- **Pendente:** liberar o acesso a `system.billing.usage`, que exige o admin do metastore, para acompanhar o custo por produto pelo próprio Databricks.

### 14/12/2026 — Job de ingestão do marketplace no bundle
- **Decisão:** `resources/job_ingestao_marketplace.yml` com duas tasks de notebook: `gerar_pedidos` → `autoloader_pedidos` (`depends_on`).
- **Escolhas:**
  - parâmetros no nível do Job (`catalogo`, `qtd_pedidos`) preenchem os widgets de mesmo nome em todas as tasks;
  - `performance_target: STANDARD`: serverless mais barato, com subida mais lenta;
  - `timeout_seconds: 1800`, como proteção contra Job travado cobrando;
  - nome `job_adw_${bundle.target}_ingestao_marketplace`.
- **Retry só no Auto Loader:** ele é **idempotente** (o checkpoint impede ler o mesmo arquivo de novo) e falha de propósito quando chega coluna nova. O gerador **não** é idempotente: um retry criaria outro arquivo e dobraria as vendas do dia, sem erro nenhum.
- **Resultado:** primeira execução com sucesso.

## Módulo 3 — Silver

### 11/12/2026 — Pipeline declarativo da silver: primeira tabela
- **Decisão:** `resources/pipeline_silver_gold.yml` (serverless, triggered, `catalog: ${var.catalog}`, schema `silver`) e `src/pipeline/silver.sql`.
- **`silver.pedidos_marketplace`** é uma streaming table, porque o bronze do marketplace só recebe inserções. Tem três expectations: `customer_id` nulo → DROP; e-mail inválido → warn; `items` nulo ou vazio → FAIL UPDATE.
- **Referência com duas partes** (`bronze.pedidos_marketplace_raw`): usa o catálogo do pipeline, então em prod lê de `adw_prod` sem nada fixo no código.
- **Regra:** fonte que só recebe inserções → streaming table; fonte com UPDATE/DELETE (como o SCD2 do ERP) → materialized view ou AUTO CDC. Uma streaming table lendo o bronze do ERP falharia no primeiro update.
- **Problemas resolvidos:**
  - JOIN com `clientes` antes de a tabela existir → `TABLE_OR_VIEW_NOT_FOUND`. O JOIN fica para quando a `silver.clientes` existir no mesmo pipeline, que resolve a ordem pelo grafo de dependências;
  - a expectation enxerga as **colunas de saída** do `SELECT`, não os aliases do `FROM` (`c.CustomerID` não funciona; é preciso trazer a coluna com um nome).
- **Cliente inexistente:** LEFT JOIN com `clientes` + expectation na coluna trazida. Com INNER JOIN, o pedido sumiria sem aparecer nas métricas de qualidade.

### 14/12/2026 — Primeira leitura das expectations
- **Resultado:** bronze com 607 linhas e silver com 602. A `cliente_informado` (DROP) barrou 5 linhas (2 + 3), e a conta fecha.
- **`email_valido` (warn):** pegou 7 linhas, que **continuam na tabela**. O warn só conta no event log. Faz sentido quando o problema não impede o uso: um e-mail inválido não afeta o faturamento.
- **Incremental:** na segunda execução, a streaming table processou só o arquivo novo.

### 14/12/2026 — Dedup dos pedidos do marketplace com AUTO CDC
- **Decisão:** separar em duas etapas:
  - `pedidos_marketplace_validados`: a streaming table com as expectations;
  - `pedidos_marketplace`: `AUTO CDC ... KEYS (order_id) SEQUENCE BY _ingested_at STORED AS SCD TYPE 1`.
- **Alternativas descartadas:**
  - MV com `row_number()`: relê tudo a cada execução;
  - `dropDuplicates` com watermark: o estado cresce, e uma duplicata fora da janela passa.
  
  O AUTO CDC é incremental, usa a própria tabela como "memória" das chaves e também resolve pedidos corrigidos e reenviados.
- **`SEQUENCE BY _ingested_at`, não `order_timestamp`:** a hora da venda não muda quando o pedido é corrigido, então não diz qual versão é a mais nova. O ideal seria um `updated_at` da origem, que o marketplace não manda.
- **Problema 1:** `bundle run` não envia código. A primeira execução "com sucesso" rodou a versão antiga do SQL. O fluxo certo é `bundle deploy; if ($?) { bundle run }`.
- **Problema 2:** depois do deploy, a tabela final ficou com 602 linhas e 595 pedidos únicos, ou seja, a dedup não tinha funcionado.
  - **Causa:** o pipeline aceitou a troca de streaming table comum para destino de AUTO CDC **sem recriar a tabela**. O `DESCRIBE HISTORY` mostrou `STREAMING UPDATE` (v7) → `DLT SETUP` → `MERGE` (v9), sem limpeza entre eles. O `MERGE` atualizou as duas cópias antigas de cada duplicata.
  - **Solução:** `bundle run --full-refresh pedidos_marketplace`. Mudar **como** uma tabela é calculada pede full refresh, e aqui isso é seguro, porque a origem tem todos os dados.
- **Resultado:** 602 validados, 7 duplicatas, **595 na final = 595 pedidos únicos**. As duplicatas idênticas, com a mesma chave e o mesmo `_ingested_at`, foram resolvidas sem erro.
- **Cuidado:** se duas versões **diferentes** chegarem com a mesma sequência, a escolha é arbitrária. A coluna do `SEQUENCE BY` precisa desempatar de verdade.

### 14/12/2026 — Itens do marketplace e resgate do preço
- **Decisão:** `itens_pedido_marketplace` como **materialized view** lendo de `pedidos_marketplace` (deduplicada). Uma streaming table falharia, porque o destino do AUTO CDC recebe MERGE. Ler da validada obrigaria a deduplicar de novo, item por item.
  - **Regra reforçada:** a escolha entre streaming table e MV depende de a fonte receber updates, não da camada.
- **Explode:** `LATERAL VIEW posexplode(items) AS posicao, item`. A posição serve de chave (`order_id` + `posicao`) e liga o item ao resgate.
- **Resgate do preço:** o `_rescued_data` guarda uma **lista paralela** à `items`. Na mesma posição, o item válido aparece nulo e o item com problema traz o valor original.
  - Uma CTE converte o JSON com `from_json(_rescued_data, 'struct<items: array<struct<unit_price: string>>>')`.
  - O preço vem de `element_at(resgate.items, posicao + 1).unit_price` (o `element_at` começa em 1), passa por `replace(',', '.')` e é convertido para `DECIMAL(10,2)`.
  - Um `coalesce` usa o preço normal e cai no resgatado só quando precisa.
- **Expectations:** `quantity > 0` → FAIL UPDATE, que é o "valor negativo → FAIL" do plano; `unit_price IS NOT NULL` → warn.
- **Resultado:** 0 itens sem preço e 0 violações. O preço em texto foi recuperado, não perdido.
- **Armadilhas da revisão:**
  - `valor_total = ...` no `SELECT` é uma **comparação** (gera booleano); o certo é `... AS valor_total`;
  - `IF NOT EXISTS` numa MV de pipeline faria a tabela nunca ser atualizada;
  - `valor_total` convertido para `DECIMAL(12,2)`, porque a conta com `discount` (double) resultaria em double.
- **Limitação conhecida:** o `replace` não trata separador de milhar (`"1.431,50"`). O gerador não produz esse caso.

### 14/12/2026 — Clientes e produtos do ERP na silver
- **Decisão:** `clientes` e `produtos` como **materialized views** com `__END_AT IS NULL`, ou seja, a versão vigente.
- **Alternativas descartadas:**
  - **AUTO CDC:** precisa de uma fonte de *eventos* de mudança, e o bronze do ERP é uma tabela de *estado* (o Lakeflow Connect já aplicou o CDC). Seria preciso ler o change data feed;
  - **streaming com `skipChangeCommits`:** no SCD2, o update da versão antiga e a inserção da nova vêm no mesmo commit, então a versão nova seria ignorada em silêncio.
- **Desvio do plano:** o plano previa AUTO CDC para `silver.clientes`. Ele foi usado onde se encaixa, nos pedidos do marketplace.
- **Escolhas:**
  - `PasswordHash` e `PasswordSalt` **não vão para a silver**. É minimização de dados: o que não existe não vaza, e nenhuma análise precisa deles. A máscara do Módulo 7 fica para e-mail e telefone;
  - em `produtos`, a categoria e a categoria pai vêm por **LEFT JOIN**, com o filtro `__END_AT` **no `ON`** (filtro do lado opcional de um LEFT JOIN vai no `ON`, senão vira INNER). Cada tabela SCD2 tem o próprio filtro, senão uma categoria renomeada duplicaria os produtos;
  - **snake_case em inglês** em toda a silver (`customer_id`, `list_price`...), igual ao marketplace, para a gold unir os canais sem renomear.
- **Resultado:** 847 clientes (o bronze tem 848 linhas; a versão antiga do cliente 1 ficou de fora), 295 produtos, todos com categoria, e o telefone atual do cliente 1.
- **Limitação:** clientes em SCD1 atribuem vendas antigas à região **atual** do cliente. Para a região da época, a gold precisaria de uma dimensão SCD2 e um JOIN por período.

### 14/12/2026 — Cliente e produto inexistentes
- **Cliente:** LEFT JOIN da validada com `clientes` e a expectation `cliente_existe` → DROP. A `cliente_informado` (nulo) foi mantida separada: são **duas métricas**, para dois problemas diferentes na origem.
- **Produto:** LEFT JOIN dos itens com `produtos` e a expectation `produto_existe` → **warn**. O cliente pagou, então é receita: com DROP, o faturamento do marketplace não bateria com o repasse do parceiro. A coluna `_produto_existe` fica na tabela, para a gold mostrar "produto não cadastrado".
- **Detalhes técnicos:**
  - o `LATERAL VIEW` vem depois de todos os JOINs do `FROM`, então foi preciso explodir numa CTE e juntar com `produtos` no SELECT final;
  - `COLUMNS * EXCEPT (_cliente_existe)` no AUTO CDC, porque depois do DROP a coluna é sempre verdadeira. Na sintaxe, `COLUMNS` vem **antes** do `STORED AS`;
  - a ordem das tabelas no arquivo não importa, porque o pipeline monta o grafo de dependências.
- **Full refresh de tudo (`--full-refresh-all`):** a expectation nova só valeria para linhas novas, e o AUTO CDC não apaga sozinho. É seguro aqui porque tudo é recalculável a partir do bronze. Não seria no pipeline de ingestão do Lakeflow Connect, que perderia o histórico do SCD2.
- **Resultado:** validados 602 → **590** (12 clientes inexistentes barrados), pedidos 595 → **583** (590 − 7 duplicatas) e **5 itens** sem cadastro, mantidos com o warn.

### 15/12/2026 — Custo: pipeline pelo Job em modo STANDARD
- **Situação:** em 14/12, o Databricks custou R$ 16,85: **Serverless SQL R$ 8,76** e **Automated Serverless R$ 8,09**. O interativo zerou, então a mudança para Job funcionou.
- **Causas:**
  - **automatizado:** ~8 execuções do pipeline, cada uma em torno de R$ 1, a maior parte para subir o compute. Duas foram desperdício: um `run` sem `deploy` e a dedup que pediu full refresh;
  - **SQL:** o warehouse já era o menor (2X-Small, 4 DBU/h, auto stop de 5 min). O custo veio da **quantidade de vezes que ele ligou**, com conferências espalhadas ao longo de horas.
- **Decisões:**
  - pipeline da silver como **task do Job** (`pipeline_task` com `${resources.pipelines.pipeline_silver_gold.id}`). Disparado pelo Job, ele herda o `performance_target: STANDARD`; rodado direto, usa o performance-optimized, mais caro;
  - `bundle run job_ingestao_marketplace --only atualizar_silver` para atualizar só a silver, sem gerar pedidos novos. Full refresh continua direto no pipeline, como exceção;
  - `max_retries: 1` na task do pipeline: ele é idempotente (checkpoints), então cobre falhas passageiras. Num FAIL UPDATE, o retry desperdiça uma execução e para;
  - conferências agrupadas numa consulta só, e expectations conferidas pela aba Data quality, que não liga o warehouse.
- **Orçamento:** o alerta passou de R$ 50 para R$ 100 por mês. O custo de executar para aprender foi aceito.

### 15/12/2026 — Pedidos do ERP na silver
- **Decisão:** `pedidos_erp` e `itens_pedido_erp` como **materialized views** (o bronze do ERP é SCD2), num arquivo próprio, `src/pipeline/silver_erp.sql`. O glob do pipeline (`src/pipeline/**`) junta os arquivos num único grafo, então a separação por canal não muda nada na execução.
- **Por que SQL e não Python:** são só JOINs, uma window e uma fórmula. Python fica para lógica dinâmica (loops gerando tabelas, UDFs, parsing complexo) e poderia conviver no mesmo pipeline.
- **Mesmo formato do marketplace**, para a gold empilhar os canais com `UNION ALL`:
  - `order_id` = `SalesOrderNumber`, vindo do header por JOIN, sem reconstruir com `concat('SO', ...)`, que copiaria uma regra do ERP para a silver;
  - `shipping_address` montado com `named_struct` a partir do `ShipToAddressID`. É o endereço **do pedido**, então neste canal a região da venda é a da época;
  - `currency` `'USD'` fixo e `payment_method` como `CAST(NULL AS STRING)`, porque um `NULL` sem tipo vira `VOID` e atrapalha o Delta e o `UNION`;
  - `posicao` com `row_number() OVER (PARTITION BY SalesOrderID ORDER BY SalesOrderDetailID) - 1`.
- **Reconciliação:** a expectation `valor_confere` (warn) compara o `valor_total` (mesma fórmula do marketplace) com o `LineTotal` do ERP, mantido como `_line_total_erp`. O cálculo usa o `UnitPrice` com as 4 casas originais e arredonda só no fim, senão sobrariam divergências de centavos.
- **JOINs:** LEFT, com o filtro `__END_AT` do lado opcional no `ON`. Um INNER faria sumir em silêncio um pedido sem endereço ou um item sem header; com LEFT, a falha vira `NULL` e pode ser medida.
- **Resultado:** 32 pedidos, 0 sem endereço, 542 itens (= bronze, o JOIN não multiplicou linhas), 0 itens sem pedido, **0 divergências de valor**.
- **Questão em aberto para a gold:** os 32 pedidos do ERP são todos de **01/06/2008**, e o marketplace é de 2026. A silver fica fiel à origem; o tratamento das datas será decidido no Módulo 4.

### 15/12/2026 — Relatório de qualidade pelo event log
- **Decisão:** a consulta `src/quality/relatorio_qualidade.sql` lê o `event_log(TABLE(...))` do pipeline, desmonta o JSON `details:flow_progress.data_quality.expectations` com `from_json` + `explode` e agrega com **uma linha por execução** (`update_id`), tabela e expectation. Fica fora de `src/pipeline/`, porque não é tabela do pipeline.
- **Por que por execução, e não um total:**
  - o event log conta as linhas **processadas** em cada execução, não as que estão na tabela;
  - streaming table: só reporta quando processa linhas novas. Numa execução sem dados, ela não gera evento nenhum, então a falta de uma linha no relatório **não** significa zero falhas;
  - materialized view: pode ser recalculada inteira e reportar tudo de novo. A `itens_pedido_marketplace` reportou 1.416/5 em três execuções seguidas; somando, daria 4.248 itens numa tabela de 1.421.
- **Detalhes técnicos:**
  - a CTE só desmonta, e a agregação fica na consulta final, porque o Spark não aceita agrupar por um generator (`explode`);
  - `sum()` em vez de pôr as contagens no `GROUP BY`, que juntaria eventos com números iguais e perderia registros;
  - `round(try_divide(falharam, passaram + falharam) * 100, 2)`: `try_divide` evita erro na divisão por zero, e o `* 100` vem **depois** da divisão.
- **Leituras do resultado:**
  - `email_valido`: 14 de 607 (2,31%), os 7 de cada lote gerado com erros;
  - `cliente_existe`: 17 falhas = 12 clientes inexistentes + os 5 sem cliente. As expectations são avaliadas **de forma independente**, então a mesma linha conta em mais de uma. A soma das falhas não é o número de linhas descartadas; esse número é `607 − 590 = 17`;
  - `valor_confere` do ERP: 0 de 542;
  - o log guarda a evolução do pipeline: `pedidos_marketplace` com expectations antes de existir a `_validados`, e itens com 1.453 linhas antes da barreira de cliente.
- **Fecha o Módulo 3.**

## Módulo 4 — Gold

### 15/12/2026 — Datas de 2008 do ERP: deslocamento na gold
- **Problema:** os 32 pedidos do ERP são de 01/06/2008 e o marketplace é de 2026. Num gráfico por mês, os canais ficam 18 anos separados.
- **Decisão:** **deslocar na gold** (opção B), mantendo a data original ao lado da ajustada. A silver continua fiel à origem.
- **Alternativas:**
  - manter as datas reais: honesto, mas a comparação entre canais no tempo não funciona;
  - gerar pedidos ERP novos de 2026 no Azure SQL: fica para o Módulo 5, junto com o teste de CDC. Pode tornar o deslocamento desnecessário.

### 16/12/2026 — Custo acumulado de dezembro: R$ 59,67
| Medidor | Valor | Origem |
|---|---|---|
| Interactive Serverless DBU | R$ 17,07 | notebooks (R$ 15,50 só em 11/12); zerado desde a troca para Job |
| Automated Serverless DBU | R$ 15,32 | Jobs, pipelines da silver e ingestão do Lakeflow Connect |
| Serverless SQL DBU | R$ 13,67 | SQL Warehouse (R$ 8,76 só em 14/12) |
| vCore | R$ 9,96 | Azure SQL serverless (origem), cobrado enquanto o banco está acordado |
| VMs do Gateway (D8ds v6 + D2ds v6 + disco P15) | R$ 2,10 | sessão de 09/12 |
| Storage e outros | R$ 1,54 | |

- **Leitura:** o Gateway, que era o maior medo, custou pouco porque foi ligado e parado na mesma sessão. O custo vem do **serverless usado para aprender**: notebooks interativos (já corrigido), execuções do pipeline e o warehouse ligando muitas vezes.
- **Ponto de atenção:** o vCore (R$ 9,96) é alto para um banco de 32 pedidos. O Azure SQL serverless cobra enquanto está acordado, e qualquer consulta o acorda (Gateway, Federation, Catalog Explorer no foreign catalog). Conferir o **auto-pause delay** do banco.
- **Ação:** auto-pause delay do Azure SQL reduzido para o mínimo permitido no portal (15 minutos).

### 17/12/2026 — Revisão: cliente sem cadastro deixa de ser descartado
- **Revisa** a decisão de 14/12 ("Cliente e produto inexistentes"), que descartava (DROP) os pedidos sem cliente ou com cliente inexistente e mantinha (warn) os itens sem produto.
- **Problema apontado:** o argumento usado para o produto ("o cliente pagou, então é receita") vale do mesmo jeito para o cliente. Com o DROP, o faturamento do marketplace ficava 17 pedidos abaixo do repasse do parceiro.
- **Princípio adotado para as ações das expectations:**
  - **FAIL UPDATE:** o problema indica falha no processo (pedido sem itens, quantidade negativa);
  - **DROP ROW:** o registro não é uma venda (corrompido, teste). Duplicatas já saem pelo AUTO CDC;
  - **warn + flag:** é uma venda real com contexto faltando (cliente ou produto sem cadastro, e-mail inválido).
- **Mudanças:**
  - `cliente_informado` e `cliente_existe` passam a warn;
  - as colunas viraram `flag_cliente_existe` e `flag_produto_existe`, sem o `_`, porque deixaram de ser técnicas: a gold as usa. A `_line_total_erp` continua técnica;
  - o AUTO CDC passa a copiar todas as colunas (`COLUMNS *`). Antes, o `EXCEPT` descartava a flag, que era sempre verdadeira depois do DROP.
- **Na gold:** as vendas com a flag falsa vão para um **membro desconhecido** da `dim_cliente` ("Cliente não identificado"), e o faturamento fica completo.
- **Alternativa descartada:** tabela de quarentena. Faz sentido quando o dado precisa ser corrigido antes de ser usado, o que não é o caso.
- **Full refresh de toda a silver:** a `pedidos_marketplace` é streaming, então sem refresh ela não buscaria os pedidos antes descartados nem teria a coluna nova nos dados antigos.
- **Resultado:** validados 590 → **607**, pedidos 583 → **600**, **17** pedidos com cliente não identificado e **5** itens sem produto, todos mantidos e sinalizados.

### 17/12/2026 — Modelo da gold: star schema de vendas (em construção)
- **Método (Kimball):** processo de negócio (vendas) → **grão** (uma linha por item vendido) → dimensões → medidas.
- **Tabelas** (`src/pipeline/gold.sql`, no mesmo pipeline da silver, com o prefixo `gold.` no nome):
  - `fato_vendas`: chaves `canal_id`, `customer_id`, `product_id`, `local_id`, `condicao_id`, `data_pedido`, `data_analise`; dimensão degenerada `order_id` + `posicao`; medidas `quantity`, `valor_total`, `custo_total`, `margem` (somáveis) e `unit_price`, `discount` (não somáveis);
  - `dim_canal` (1 ERP, 2 Marketplace, com `VALUES`), `dim_cliente`, `dim_produto` (com `list_price` e `standard_cost`), `dim_local`, `dim_condicao` e `dim_data` (gerada).
- **Decisões:**
  - **membro desconhecido -1** em cliente, produto e local, com nome legível ("Cliente não identificado", "Produto não cadastrado", "LOCAL NÃO INFORMADO"). Toda chave da fato aponta para uma linha que existe na dimensão;
  - **`dim_local` com grão de CEP** (o grão mais fino não impede agregar por cidade ou estado). Chave por **hash** (`xxhash64` de `país|estado|cidade|CEP`, com `upper(trim())` e `coalesce`), porque um `row_number()` mudaria os IDs a cada endereço novo e uma MV não aceita `IDENTITY`. A limpeza fica **dentro** da expressão do hash, para a fato, que lê os valores crus, calcular a mesma chave;
  - **`dim_condicao`** no lugar de uma `dim_pedido`: uma linha por combinação de moeda, pagamento e cupom (*junk dimension*), e não uma por pedido, que cresceria como a fato. O hash é calculado com os NULLs, e os rótulos ("NÃO INFORMADO", "SEM CUPOM") aparecem só nas colunas exibidas;
  - **"muda a cada venda → fato; característica fixa → dimensão"**: `unit_price` e `discount` na fato, `standard_cost` e `list_price` na `dim_produto`, e `custo_total` (somável) calculado na fato;
  - **custo desconhecido fica NULL, nunca 0.** Com zero, a margem dos itens sem cadastro seria 100% da receita. A margem percentual deve dividir só pela receita com custo conhecido;
  - a fato parte dos **itens** (`itens LEFT JOIN pedidos`) e tira do item o que pertence ao grão (`order_id`, `order_timestamp`). Um item sem pedido continua no faturamento, com as chaves em -1;
  - `data_analise` = `data_pedido` + 18 anos **só no canal ERP**, aplicando a decisão de 15/12 na fato (e não na `dim_data`, que não sabe o canal).
- **`dim_data`:** gerada com `explode(sequence(min(data_pedido), max(data_analise), INTERVAL 1 DAY))`, com os limites lidos da fato numa CTE separada (agregação e generator não ficam no mesmo SELECT). Não usa `current_date`, que deixaria a MV não determinística. Os nomes de mês e de dia em português vêm de `element_at(array(...), month(data))`.

### 18/12/2026 — Gold no ar: revisão completa e conferência
- **Revisão antes de rodar:** nenhum erro de sintaxe. Um problema de lógica: no ERP, o `named_struct` do endereço **nunca é NULL** (com o LEFT JOIN sem par, ele vira um struct com campos nulos). O filtro `shipping_address IS NOT NULL` não protegia nada. A dimensão e a fato passaram a testar `shipping_address.city`, que cobre os dois casos.
- **Uma execução** do pipeline pelo Job (modo STANDARD), com as 7 tabelas de uma vez.
- **Conferência** (uma consulta só):
  - **nenhuma venda perdida:** 2.008 linhas na fato = 2.008 itens na silver (542 ERP + 1.466 marketplace); receita R$ 3.933.301,70 igual nas duas camadas;
  - **nenhuma chave órfã:** 0 em cliente, produto, local, condição e data (`LEFT ANTI JOIN` da fato com cada dimensão);
  - **nenhuma chave duplicada:** 0 na `dim_local` e na `dim_condicao` (as chaves por hash).
- **Lição:** a revisão encontra o que está errado no código; a conferência encontra o que está errado nos dados. As duas são necessárias.

### 18/12/2026 — Desvio do plano: star schema como base das MVs de negócio
- **O plano previa** um `gold.sql` com 3 ou 4 MVs prontas (faturamento diário, top produtos, clientes por receita, vendas por região), cada uma lendo direto da silver.
- **O que foi feito:** primeiro a star schema (`fato_vendas` + dimensões), e as MVs do plano vão **em cima dela**, num arquivo separado (`src/pipeline/gold_consumo.sql`).
- **Por quê:** as regras (os dois canais, o -1, o hash, as datas de 2008, a margem) ficam escritas **uma vez** na fato. Cada MV de negócio vira um `GROUP BY` simples, sem repetir JOINs nem arriscar regras divergentes entre os relatórios.
- **Ainda no plano do Módulo 4:** Liquid Clustering na `fato_vendas`; MERGE manual e time travel/`RESTORE` numa tabela `gold.metas_vendas` fora do pipeline (tabelas de pipeline pertencem a ele e não devem receber MERGE ou RESTORE manuais).

### 18/12/2026 — MVs de negócio e Liquid Clustering na fato
- **4 MVs** em `src/pipeline/gold_consumo.sql`, todas `fato_vendas` + dimensões + `GROUP BY`:
  - `faturamento_diario` (dia × canal, por `data_analise`, para comparar os canais no mesmo eixo de tempo);
  - `top_produtos` e `clientes_receita` (um produto ou cliente por linha, com ranking);
  - `vendas_regiao` (país × estado × canal; o grão é mais grosso que o CEP da `dim_local`).
- **Decisões:**
  - **ranking sem `LIMIT`:** a MV guarda todos os produtos e clientes com a posição, e o consumidor filtra (`WHERE ranking <= 10`). `DENSE_RANK() OVER (ORDER BY receita DESC)`, **sem `PARTITION BY`**: particionar pelo próprio produto deixaria todos em 1º lugar;
  - **margem %** = `try_divide(sum(margem), sum(receita com custo conhecido))`. Dividir pela receita total subestima o percentual nos dias com itens do produto -1;
  - **clientes distintos** em `vendas_regiao` ignoram o -1 (`COUNT(DISTINCT CASE WHEN customer_id <> -1 ...)`). Os pedidos sem cadastro continuam em pedidos e receita, mas não contam como "1 cliente";
  - **INNER JOIN com as dimensões** só porque a conferência provou 0 chaves órfãs;
  - a linha -1 da `dim_local` passou a ter "NÃO INFORMADO" também em estado e país, para aparecer rotulada em qualquer nível de agregação.
- **Erro que vale lembrar:** com o alias `margem` no SELECT, `margem / receita` resolveria para a **coluna** `fv.margem` da fato, porque a coluna da tabela ganha do lateral alias.
- **Liquid Clustering:** `CLUSTER BY (data_analise, product_id)` na `fato_vendas`, os filtros mais comuns de dashboard (período e produto). `canal_id` ficou de fora: com 2 valores, quase não ajuda a pular arquivos.
  - **`CLUSTER BY AUTO` descartado aqui:** ele escolhe as chaves pelo histórico de consultas, que a fato nova não tem, e a escolha explícita permite testar a hipótese no Query Profile. É a escolha para produção, com padrões de consulta que mudam. *(Correção em 21/12: eu tinha escrito que o AUTO exigia ligar o Predictive Optimization, um custo extra. O histórico da `metas_vendas` mostrou que o Predictive Optimization **já está ativo** na conta: a tabela nasceu com `clusterByAuto: true` e recebeu um OPTIMIZE automático.)*
  - **Teste de pruning não feito:** com 2.008 linhas a fato cabe em 1 arquivo, então não há arquivos para pular. O ganho só aparece em tabelas com muitos arquivos.
- **Conferência:** a receita das 4 MVs = **R$ 3.933.301,70**, igual à fato (nenhum JOIN perdeu ou duplicou linhas); 1 só produto com `ranking = 1`.

### 21/12/2026 — MERGE, time travel e RESTORE na `gold.metas_vendas` (fecha o Módulo 4)
- **Por que uma tabela fora do pipeline:** MVs e streaming tables pertencem ao pipeline. Um MERGE ou RESTORE manual nelas seria sobrescrito no próximo update. A `metas_vendas` é uma tabela Delta comum, mantida à mão (`labs/modulo4_metas_merge.sql`).
- **Tabela:** meta de receita com grão **ano × mês × canal**. Carga inicial de 6 metas (out a dez/2026, dois canais).
- **MERGE:** a revisão chega numa temp view com `VALUES`. O `ON` usa o grão. **No UPDATE vai só o que muda** (`meta_receita`, `atualizado_em`); **no INSERT vai a linha inteira**. O `atualizado_em` vem de `current_timestamp()` no próprio MERGE, porque é o momento da alteração e não um dado da origem. Resultado: 1 linha atualizada e 1 inserida.
  - O INSERT **não é idempotente**: rodar o arquivo de novo duplicaria as metas. O MERGE é: a mesma revisão aplicada duas vezes dá o mesmo resultado.
- **O histórico** (`DESCRIBE HISTORY`): v0 CREATE, v1 WRITE (INSERT), v2 MERGE, **v3 OPTIMIZE automático** (auto compaction juntou 3 arquivos em 1), v4 UPDATE sem WHERE (o acidente), v5 RESTORE.
  - **Nem toda versão muda os dados:** v2 e v3 têm o mesmo conteúdo, e a v3 só reorganizou os arquivos.
  - **Deletion vectors:** o MERGE (1 linha de 6) só marcou a linha antiga como apagada, sem reescrever o arquivo. O UPDATE (7 de 7) reescreveu o arquivo inteiro, porque não havia o que preservar.
  - **Predictive Optimization já ativo:** a tabela nasceu com `clusterByAuto: true` sem que isso fosse pedido.
- **Time travel:** `VERSION AS OF 1` mostrou a meta de nov/2026 canal 1 em 10000.00, antes da revisão para 10299.00.
- **RESTORE `TO VERSION AS OF 3`** (com dados iguais aos da v2, mas já compactada): voltaram as 7 metas, até os timestamps originais.
  - O RESTORE **não apaga o histórico**: cria uma versão nova (v5) que aponta para os arquivos antigos. A v4 continua lá, o que deixa a operação auditável e reversível.
  - Ele **não copia dados**: só repõe no transaction log os arquivos antigos, que ainda estavam no storage. Por isso é instantâneo.
- **Limite (time travel):** time travel e RESTORE dependem de os arquivos antigos existirem. O `VACUUM` (que o Predictive Optimization pode rodar sozinho) apaga os arquivos não referenciados com mais de 7 dias. **Time travel desfaz acidentes recentes; não é backup.**

## Módulo 5 — CDC com o Gateway ligado

### 21/12/2026 — Preparação da sessão do Gateway
- **Prazo:** o Gateway foi parado em 09/12 e o Change Tracking retém as mudanças por 30 dias. A sessão precisa acontecer antes de ~08/01/2027; depois disso, o Gateway perde a posição e exigiria recarga completa (e o full refresh apagaria o SCD2).
- **Cenários**, todos no **mesmo pedido novo** (a história de um pedido: nasce, muda e perde um item), sem mexer nos pedidos de 2008:
  1. **INSERT:** pedido de 2026 com 3 itens (produtos 680, 706 e 707);
  2. **3 UPDATEs seguidos** na quantidade do 707 (2 → 10 → 12 → 7). Esperado: só **1 versão nova** no SCD2, porque o CT registra só *que* a linha mudou, e o Gateway lê o valor final;
  3. **DELETE** do 680. Esperado: a linha é **fechada** na bronze (`__END_AT`) e some da silver e da gold.
  - O UPDATE simples (telefone do cliente) ficou de fora: já foi provado no Módulo 2.
- **Pedidos novos em 2026:** a regra da `data_analise` passou a deslocar só os pedidos do ERP até 2008 (`canal_id = 1 AND data_pedido <= '2008-12-31'`). O deslocamento vira uma correção dos dados antigos, não uma regra do canal; sem isso, o pedido novo iria para 2044.
- **Na origem (T-SQL):**
  - o `SalesOrderID` vem de uma **SEQUENCE** (`NEXT VALUE FOR SalesLT.SalesOrderNumber`), não de IDENTITY. O número é reservado numa variável antes do INSERT do header e reusado nos itens; a variável só existe dentro do lote;
  - o `SalesOrderDetailID` é IDENTITY e fica fora do INSERT. Os itens são identificados por `SalesOrderID + ProductID` (cada produto aparece uma vez no pedido);
  - `SalesOrderNumber`, `TotalDue` e `LineTotal` são colunas calculadas: aparecem como NOT NULL sem default, mas não podem ser inseridas;
  - o desconto é **fração** (0.10 = 10%). Um valor 100 geraria receita negativa;
  - antes de um UPDATE ou DELETE na origem, rodar um `SELECT` com o mesmo `WHERE` (na revisão, um DELETE filtrado só pelo pedido apagaria os 3 itens).
- **Valores esperados**, escritos antes de ligar (`labs/modulo5_conferencia.sql`): bronze com 4 linhas do pedido; silver com 2 itens (1331.30 + 220.44 = 1551.74); gold com receita de **3.934.853,44** e o pedido novo sem deslocamento de data.
  - Os itens 680 e 706 terminam em ,xx5 no `LineTotal` (6 casas). A diferença de 0.005 para a silver (2 casas) fica dentro da tolerância de 0.01 da `valor_confere`.
- **Efeito colateral conhecido:** a `posicao` (`row_number` por `SalesOrderDetailID`) é renumerada quando um item é apagado. Não quebra a fato (MV recalculada), mas mostra que `order_id + posicao` não é chave estável.
- **Scripts:** `labs/modulo5_origem.sql` (com o marcador `<pedido>` nos cenários 2 e 3) e `labs/modulo5_conferencia.sql`.

### 21/12/2026 — Sessão do Gateway: INSERT, UPDATE e DELETE até a gold
- **Tempo ligado:** de 15:55 às 16:19 (~23 min; estimativa era 35). VMs prontas e flows lendo o CT em ~9 min. Parado com `stop` (estado `IDLE`, cluster `TERMINATED`, nenhuma VM no portal).
- **Pré-voo:** o login OAuth da CLI tinha expirado (`refresh token is invalid`). Resolvido com `databricks auth login` **antes** de ligar. Um comando simples da CLI passa a ser o primeiro item do pré-voo.
- **Pedido número 1:** a SEQUENCE `SalesLT.SalesOrderNumber` nunca tinha sido usada (os pedidos de exemplo foram carregados com ID explícito) e devolveu 1. Não houve conflito, mas a sequence e os dados não estavam sincronizados: num sistema real, isso pode gerar um ID existente e falha por chave duplicada.
- **Rodada 1 (INSERT)** → ingestão → bronze com 3 linhas abertas e `__is_snapshot: false` (chegaram como mudança, não como carga inicial). O "portão" (ver o 707 com quantidade 2 antes da rodada 2) garantiu que a versão original existisse no SCD2.
- **Rodada 2 (3 UPDATEs + DELETE)** → ingestão → bronze exatamente como o esperado:
  - 680: linha fechada (`__END_AT` = v8). O DELETE **fecha** a linha no SCD2, não a apaga;
  - 707: versão de quantidade 2 (v4 → v7) e versão de quantidade 7 (v7, aberta). **O salto de v4 para v7** prova que houve mudanças intermediárias (v5 e v6, os UPDATEs para 10 e 12), cujos valores o CT não guardou.
- **Silver e gold:** 2 itens (1331.30 + 220.44), `posicao` renumerada (o 707 passou de 2 para 1), receita **R$ 3.934.853,44** (+1.551,74) e o `SO1` com `data_analise` = `data_pedido` = 2026-12-21. A regra nova da data funcionou.
- **Achado: `__cdc_timestamp_value` não é o horário da mudança.** O INSERT (19:06 UTC) recebeu 10/12 01:14 UTC, o horário da alteração do Módulo 2; o UPDATE e o DELETE receberam o horário do INSERT. Hipótese: com CT, que não guarda horário, o conector aproxima com o momento da mudança anterior. Conclusão: as colunas do SCD2 **ordenam** versões; a data de negócio vem de uma coluna da origem.
- **Decisão sobre a `posicao` (opção A):** mantida como está e registrada como **limitação conhecida**. Ela é renumerada quando um item é apagado (o 707 passou de 2 para 1), então `order_id + posicao` não é chave estável. Hoje não quebra nada: a fato é MV recalculada inteira e nenhum sistema externo guarda a chave. Se houver carga incremental (MERGE na fato) ou referência externa aos itens, criar um `item_id` estável: `SalesOrderDetailID` no ERP e `order_id + posicao` no marketplace (lá a lista é substituída inteira pelo AUTO CDC). A `posicao` passaria a ser só ordem de exibição.
- **`ModifiedDate` não muda no UPDATE:** o AdventureWorksLT não tem trigger para isso. Quem altera o registro precisa preenchê-lo.
- **Custo:** a conferir no Cost Management em 24 a 48 h (estimativa: Gateway ~R$ 3 a 5, ingestões e pipeline ~R$ 2 a 4).
