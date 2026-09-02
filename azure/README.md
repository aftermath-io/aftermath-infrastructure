# Aftermath Azure Bicep (MVP)

This stays intentionally simple: public Azure endpoints, ACR admin credentials,
and Container App secrets. `deployApps` defaults to `false`, so the initial
deployment creates the shared infrastructure without requiring application
images. Set it to `true` only after the `portal` and `ingestion` images exist
in ACR.

For a complete no-local-CLI procedure for configuring already provisioned
services through Azure Portal, see [Azure Portal deployment and operation in
the root README](../README.md#azure-portal-deployment-and-operation).

## Resources

- Azure Container Registry
- Azure Container Apps Environment
- Portal Container App
- Ingestion Container App
- Event Consumer Container App
- Trace Consumer Container App
- Manual migration Container Apps Job
- Azure Database for MySQL Flexible Server 8.4
- Azure Managed Redis
- Azure Event Hubs with Kafka endpoint
- Log Analytics workspace

## 1. First deployment: infrastructure only

Create the resource group:

```bash
az group create \
  --name rg-aftermath-prod \
  --location westeurope
```

Set the MySQL password locally:

```bash
export MYSQL_ADMIN_PASSWORD='replace-me'
```

Deploy with `deployApps=false` (this is also the default in `prod.bicepparam`):

```bash
az deployment group create \
  --resource-group rg-aftermath-prod \
  --template-file main.bicep \
  --parameters prod.bicepparam \
  --parameters mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD"
```

This succeeds without any portal or ingestion image in ACR.

Get the generated ACR name:

```bash
ACR_NAME=$(az deployment group show \
  --resource-group rg-aftermath-prod \
  --name main \
  --query properties.outputs.registryName.value \
  -o tsv)

echo "$ACR_NAME"
```

If you used a custom deployment name, replace `main` above with that deployment name. An easier alternative is:

```bash
ACR_NAME=$(az acr list \
  --resource-group rg-aftermath-prod \
  --query '[0].name' \
  -o tsv)
```

## 2. Build and push the first images

From the application repositories, build and push one image for Portal and one for Ingestion.

Example with ACR Build:

```bash
az acr build \
  --registry "$ACR_NAME" \
  --image portal:bootstrap \
  /path/to/aftermath-portal

az acr build \
  --registry "$ACR_NAME" \
  --image ingestion:bootstrap \
  /path/to/aftermath-ingestion-api
```

You can use your normal GitHub Actions pipelines instead. The only requirement is that both image tags exist before enabling the apps.

## 3. Second deployment: applications

Generate/set the Laravel app key, for example:

```bash
export APP_KEY='base64:...'
```

Now enable the apps and point Bicep at the image tags that exist in ACR:

```bash
az deployment group create \
  --resource-group rg-aftermath-prod \
  --name aftermath-apps \
  --template-file main.bicep \
  --parameters prod.bicepparam \
  --parameters mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD" \
               appKey="$APP_KEY" \
               deployApps=true \
               portalImageTag=bootstrap \
               ingestionImageTag=bootstrap
```

That creates:

- `aftermath-prod-portal`
- `aftermath-prod-ingestion`
- `aftermath-prod-event-consumer`
- `aftermath-prod-trace-consumer`
- `aftermath-prod-migrate`

Portal, event consumer, trace consumer, and migration job all use the same `portal` image.

## 4. Run migrations

After the app deployment:

```bash
az containerapp job start \
  --name aftermath-prod-migrate \
  --resource-group rg-aftermath-prod
```

## Normal CI/CD afterwards

For later releases you do not need the bootstrap flow again. The application pipeline can:

1. Build `portal:<git-sha>` or `ingestion:<git-sha>`.
2. Push it to ACR.
3. Run `az deployment group create` with `deployApps=true` and the new image tag(s), or simply update the affected Container App image.
4. Run the migration job when the portal image changes.

## MVP hardening deliberately postponed

- Managed Identity + `AcrPull` instead of ACR admin credentials
- Key Vault references instead of Container App secret values
- VNet/private endpoints for MySQL, Redis and Event Hubs
- Custom domains and certificates
- Event Hub/KEDA scaling for consumers
