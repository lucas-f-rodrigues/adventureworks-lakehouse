# Databricks notebook source

from pyspark.sql import functions as F


dbutils.widgets.text("catalogo", "adw_dev")
catalogo = dbutils.widgets.get("catalogo")

checkpoint = f"/Volumes/{catalogo}/bronze/landing/_checkpoints/pedidos_marketplace_raw"

query = (spark.readStream
    .format("cloudFiles")                          # isso é o Auto Loader
    .option("cloudFiles.format", "json")           # formato dos arquivos
    .option("cloudFiles.schemaLocation", checkpoint)    # onde guarda o schema inferido
    .option("cloudFiles.schemaHints", "items.element.unit_price DECIMAL(10,2)")
    .option("cloudFiles.inferColumnTypes", "true")
    .load(f"/Volumes/{catalogo}/bronze/landing/marketplace/pedidos")
    .withColumn("_source_file", F.col("_metadata.file_path"))
    .withColumn("_ingested_at", F.current_timestamp())
 .writeStream
    .option("checkpointLocation", checkpoint)           # onde guarda quais arquivos já leu
    .option("mergeSchema", "true")   # deixa a tabela Delta ganhar as colunas novas?
    .trigger(availableNow=True)                    # processa o que tem e desliga
    .toTable(f"{catalogo}.bronze.pedidos_marketplace_raw"))


query.awaitTermination()