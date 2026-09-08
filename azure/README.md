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
- Manual tenant-migration Container Apps Job
- Azure Database for MySQL Flexible Server 8.4
- Azure Managed Redis
- Azure Event Hubs with Kafka endpoint
- Log Analytics workspace

## 1. First deployment: infrastructure only

Create the resource group:

```bash
az group create \
  --name rg-aftermath-prod \
  --location germanywestcentral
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
               mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD"
```

This succeeds without any portal or ingestion image in ACR.

### Regional capacity

The production parameters place Container Apps, Event Hubs, and observability
in `germanywestcentral`. Azure has not made MySQL Flexible Server or Azure
Managed Redis capacity available for this subscription in that region, so
`mysqlLocation` and `redisLocation` are set to `swedencentral`. The services
communicate through their public TLS endpoints, so this split is supported.

Both service-location parameters default to `location`, and can be overridden
without moving the rest of the stack:

```bash
az deployment group create \
  --resource-group rg-aftermath-prod \
  --template-file main.bicep \
  --parameters prod.bicepparam \
               mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD" \
               mysqlLocation=swedencentral \
               redisLocation=swedencentral
```

If Azure returns a capacity error in the future, select another region that
supports both services for this subscription and pass it for the affected
parameter. Existing MySQL and Redis resources cannot be moved between regions;
changing either location applies when creating a replacement resource.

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

From the infrastructure repository root, build and push one image for Portal
and one for Ingestion. The paths below are the `portal` and `ingestion` links
created by `scripts/init-links.sh`.

This subscription does not permit ACR Tasks, so build locally and push directly
to the registry. Ensure Docker Desktop is running, then authenticate and get
the registry login server:

```bash
ACR_LOGIN_SERVER=$(az acr show \
  --name "$ACR_NAME" \
  --resource-group rg-aftermath-prod \
  --query loginServer \
  --output tsv)

az acr login --name "$ACR_NAME"

docker build --tag "$ACR_LOGIN_SERVER/portal:bootstrap" ./portal
docker push "$ACR_LOGIN_SERVER/portal:bootstrap"

docker build --tag "$ACR_LOGIN_SERVER/ingestion:bootstrap" ./ingestion
docker push "$ACR_LOGIN_SERVER/ingestion:bootstrap"
```

You can use normal GitHub Actions pipelines instead; they must build on the
runner and push to ACR rather than submit an ACR Task. The only requirement is
that both image tags exist before enabling the apps.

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
               mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD" \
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
- `aftermath-prod-tenants-migrate`

Portal, event consumer, trace consumer, and migration job all use the same `portal` image.

## Application configuration

The Bicep parameters are the complete desired state for Laravel configuration.
Use one JSON object per application and category:

| File | Commit? | Purpose |
| --- | --- | --- |
| `azure/config/prod/portal.environment.json` | Yes | Portal non-secret settings, also used by Portal consumers and migration jobs |
| `azure/config/prod/ingestion.environment.json` | Yes | Ingestion non-secret settings |
| `azure/config/prod/portal.secrets.json` | No | Portal secrets; copy its committed `.example` file first |
| `azure/config/prod/ingestion.secrets.json` | No | Ingestion secrets; copy its committed `.example` file first |

To add a normal environment variable, add its name and value to the appropriate
tracked `*.environment.json` file. `prod.bicepparam` loads both maps
automatically, so no Bicep change is needed. The initial maps contain the
stable, non-secret defaults from each linked application's `.env`, with
production-safe logging. For example:

```json
{
  "LOG_CHANNEL": "stderr",
  "MAIL_MAILER": "ses"
}
```

The environment maps must not contain names already managed by the template:
`APP_ENV`, `APP_DEBUG`, `APP_KEY`, `APP_URL`, `CENTRAL_DOMAINS`,
`DB_*`, `REDIS_*`, or `KAFKA_*`.

To add a secret, create ignored local maps from the examples and add its name
and value to the relevant file:

```bash
cp azure/config/prod/portal.secrets.json.example \
   azure/config/prod/portal.secrets.json
cp azure/config/prod/ingestion.secrets.json.example \
   azure/config/prod/ingestion.secrets.json
```

These files are ignored by Git. The template stores secrets as Container App
secrets and supplies each only to its matching workload: Portal secrets go to
Portal, its consumers, and migration jobs; Ingestion secrets go only to
Ingestion. Keep the local files in the deployment host's protected secret
store, or generate their JSON content from CI/CD secrets before deployment.

Deploy the complete maps each time:

```bash
az deployment group create \
  --resource-group rg-aftermath-prod \
  --name aftermath-apps \
  --template-file main.bicep \
  --parameters prod.bicepparam \
               mysqlAdminPassword="$MYSQL_ADMIN_PASSWORD" \
               appKey="$APP_KEY" \
               deployApps=true \
               portalImageTag="$PORTAL_IMAGE_TAG" \
               ingestionImageTag="$INGESTION_IMAGE_TAG" \
               portalSecrets=@azure/config/prod/portal.secrets.json \
               ingestionSecrets=@azure/config/prod/ingestion.secrets.json
```

Removing an entry from a map removes that application setting or secret at the
next deployment; changing an entry creates updated Container Apps revisions.
Do not place secret values in `prod.bicepparam` or commit them to this
repository.

## 4. Run migrations

After a Portal deployment that contains migrations, run the central migration
job first, followed by the tenant migration job:

```bash
az containerapp job start \
  --name aftermath-prod-migrate \
  --resource-group rg-aftermath-prod

az containerapp job start \
  --name aftermath-prod-tenants-migrate \
  --resource-group rg-aftermath-prod
```

`tenants:migrate` applies migrations from `database/migrations/tenant` to
every existing tenant database. The Portal receives its generated Container
App hostname as `CENTRAL_DOMAINS` by default; provide `portalCentralDomain` at
deployment time when a custom central domain is used.

## Normal CI/CD afterwards

For later releases you do not need the bootstrap flow again. The application pipeline can:

1. Build `portal:<git-sha>` or `ingestion:<git-sha>`.
2. Push it to ACR.
3. Run `az deployment group create` with `deployApps=true` and the new image tag(s), or simply update the affected Container App image.
4. Run the central and tenant migration jobs, in that order, when the Portal
   image changes.

## MVP hardening deliberately postponed

- Managed Identity + `AcrPull` instead of ACR admin credentials
- Key Vault references instead of Container App secret values
- VNet/private endpoints for MySQL, Redis and Event Hubs
- Custom domains and certificates
- Event Hub/KEDA scaling for consumers
