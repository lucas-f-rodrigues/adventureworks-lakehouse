# Databricks notebook source
# MAGIC %md
# MAGIC # Gerador de pedidos do marketplace
# MAGIC
# MAGIC Gera um arquivo JSON Lines (um pedido por linha) no Volume `bronze.landing`,
# MAGIC usando clientes e produtos reais do bronze (versão vigente do SCD2).
# MAGIC Uma fração dos pedidos recebe erros de propósito, para as expectations da silver.

# COMMAND ----------

import copy
import json
import os
import random
from datetime import datetime, timedelta, timezone

from pyspark.sql import functions as F
from pyspark.sql.window import Window

# COMMAND ----------

# Parâmetros: no notebook aparecem como widgets no topo; num Job vêm de base_parameters
dbutils.widgets.text("catalogo", "adw_dev")
dbutils.widgets.text("data", "")  # vazio = hoje (UTC), formato AAAA-MM-DD
dbutils.widgets.text("qtd_pedidos", "200")
dbutils.widgets.text("taxa_erros", "0.05")
dbutils.widgets.dropdown("injetar_valor_negativo", "false", ["false", "true"])
dbutils.widgets.text("seed", "")  # vazio = aleatório

catalogo = dbutils.widgets.get("catalogo")
data_str = dbutils.widgets.get("data") or datetime.now(timezone.utc).strftime("%Y-%m-%d")
data = datetime.strptime(data_str, "%Y-%m-%d").replace(tzinfo=timezone.utc)
qtd_pedidos = int(dbutils.widgets.get("qtd_pedidos"))
taxa_erros = float(dbutils.widgets.get("taxa_erros"))
# Desligado por padrão: quantidade negativa dispara FAIL UPDATE e para o pipeline inteiro
injetar_valor_negativo = dbutils.widgets.get("injetar_valor_negativo") == "true"
seed = dbutils.widgets.get("seed")

# Gerador aleatório próprio: com a mesma seed, os mesmos pedidos (exceto o lote no order_id)
rng = random.Random(int(seed) if seed else None)

# COMMAND ----------

def vigente(tabela):
    """Lê uma tabela SCD2 do bronze e mantém só a versão vigente de cada linha."""
    return spark.read.table(f"{catalogo}.bronze.{tabela}").filter(F.col("__END_AT").isNull())


customer = vigente("customer").select("CustomerID", "EmailAddress")
customeraddress = vigente("customeraddress").select("CustomerID", "AddressID", "AddressType")
address = vigente("address").select("AddressID", "City", "StateProvince", "CountryRegion", "PostalCode")

# Um endereço por cliente: preferimos "Shipping"; se não houver, fica o "Main Office".
# A preferência é explícita (não depende da ordem alfabética) e o AddressID desempata,
# então o resultado é determinístico.
preferencia = F.when(F.col("AddressType") == "Shipping", 0).otherwise(1)
janela = Window.partitionBy("CustomerID").orderBy(preferencia, "AddressID")

clientes = (
    customer
    .join(customeraddress, on="CustomerID", how="inner")  # inner: só clientes com endereço
    .join(address, on="AddressID", how="inner")
    .withColumn("rn", F.row_number().over(janela))       # numera os endereços de cada cliente
    .filter(F.col("rn") == 1)                             # fica só o preferido
    .drop("rn", "AddressType", "AddressID")
)

produtos = vigente("product").select("ProductID", "ListPrice")

# Poucas centenas de linhas: cabem no driver. O orderBy garante a mesma ordem a cada
# execução, senão a seed não reproduziria os mesmos sorteios.
lista_clientes = clientes.orderBy("CustomerID").collect()
lista_produtos = produtos.orderBy("ProductID").collect()
print(f"{len(lista_clientes)} clientes com endereço, {len(lista_produtos)} produtos")

# COMMAND ----------

# Identifica a execução: evita order_id repetido se o gerador rodar 2x no mesmo dia
lote = datetime.now(timezone.utc).strftime("%H%M%S")


def gerar_pedido(seq):
    """Monta um pedido válido a partir de um cliente e de 1 a 4 produtos sorteados."""
    cliente = rng.choice(lista_clientes)
    momento = data + timedelta(seconds=rng.randint(0, 86399))  # instante aleatório no dia

    itens = []
    for produto in rng.sample(lista_produtos, k=rng.randint(1, 4)):  # sample: sem produto repetido
        preco = float(produto.ListPrice) * rng.uniform(0.90, 1.05)   # preço próprio, perto do ERP
        itens.append({
            "product_id": produto.ProductID,
            "quantity": rng.randint(1, 5),
            "unit_price": round(preco, 2),
            "discount": rng.choice([0.0, 0.0, 0.0, 0.05, 0.10]),
        })

    return {
        "order_id": f"MKT-{data:%Y%m%d}-{lote}-{seq:04d}",
        "order_timestamp": momento.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "customer_id": cliente.CustomerID,
        "customer_email": cliente.EmailAddress,
        "shipping_address": {
            "city": cliente.City,
            "state_province": cliente.StateProvince,
            "country_region": cliente.CountryRegion,
            "postal_code": cliente.PostalCode,
        },
        "items": itens,
        "payment_method": rng.choice(["credit_card", "credit_card", "debit_card", "paypal", "gift_card"]),
        "currency": "USD",
        "coupon_code": rng.choice([None, None, None, "BLACKFRIDAY", "FRETEGRATIS"]),
    }


ERROS = ["cliente_inexistente", "cliente_nulo", "produto_inexistente",
         "email_invalido", "preco_texto", "duplicado"]
if injetar_valor_negativo:
    ERROS.append("quantidade_negativa")


def injetar_erro(pedido, tipo):
    """Estraga o pedido de um jeito específico (o 'duplicado' é tratado no laço principal)."""
    item = rng.choice(pedido["items"])
    if tipo == "cliente_inexistente":
        pedido["customer_id"] = rng.randint(900000, 999999)  # fora da faixa do SalesLT
    elif tipo == "cliente_nulo":
        pedido["customer_id"] = None
    elif tipo == "produto_inexistente":
        item["product_id"] = rng.randint(90000, 99999)
    elif tipo == "email_invalido":
        pedido["customer_email"] = (pedido["customer_email"] or "sem_email").split("@")[0] + "@"
    elif tipo == "preco_texto":
        # "1431,50" em vez de 1431.5: com schemaHints no Auto Loader, vai para o _rescued_data
        item["unit_price"] = f"{item['unit_price']:.2f}".replace(".", ",")
    elif tipo == "quantidade_negativa":
        item["quantity"] = -item["quantity"]

# COMMAND ----------

pedidos, contagem = [], {}
for seq in range(1, qtd_pedidos + 1):
    pedido = gerar_pedido(seq)
    if rng.random() < taxa_erros:
        tipo = rng.choice(ERROS)
        contagem[tipo] = contagem.get(tipo, 0) + 1
        if tipo == "duplicado":
            if pedidos:
                # Reenvio: cópia idêntica de um pedido anterior, com o mesmo order_id
                pedidos.append(copy.deepcopy(rng.choice(pedidos)))
        else:
            injetar_erro(pedido, tipo)
    pedidos.append(pedido)

# Volumes do Unity Catalog aparecem como caminho de arquivo (/Volumes/...): dá para usar open()
pasta = f"/Volumes/{catalogo}/bronze/landing/marketplace/pedidos/{data:%Y-%m-%d}"
os.makedirs(pasta, exist_ok=True)
arquivo = f"{pasta}/pedidos_{lote}.json"

with open(arquivo, "w", encoding="utf-8") as f:
    for pedido in pedidos:
        f.write(json.dumps(pedido, ensure_ascii=False) + "\n")  # JSON Lines: um pedido por linha

print(f"{len(pedidos)} linhas gravadas em {arquivo}")
print("Erros injetados:", contagem)
