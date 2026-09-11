# Aftermath Infrastructure

Local development infrastructure for Aftermath. This repository brings together
the multi-tenant **portal** application and the **ingestion** API with MySQL
and Kafka, so events submitted to the API are consumed by the portal.

## What this repository manages

This is an orchestration repository, not a monorepo for the applications.
Setup creates two ignored symlinks:

| Path | Linked repository | Responsibility |
| --- | --- | --- |
| `portal` | `../aftermath` | Laravel web application and Kafka consumer |
| `ingestion` | `../aftermath-ingestion-api` | Laravel HTTP ingestion API and Kafka publisher |

Changes to application code should be committed in the respective linked
repository. This repository owns Docker Compose, setup scripts, local network
configuration, and service shortcuts.

## Developing the applications

Open the application repositories directly when developing application code:

- [Portal](https://github.com/Dakoni4400/aftermath) (`../aftermath`)
- [Ingestion API](https://github.com/Dakoni4400/aftermath-ingestion-api) (`../aftermath-ingestion-api`)

The `portal` and `ingestion` paths in this repository are convenience symlinks
for Docker Compose. Keep Compose, bootstrap, and shared local-infrastructure
changes here; make application changes in the corresponding repository.

### Local application configuration

Each Laravel application's `.env` file belongs in its linked application
repository (`portal/.env` and `ingestion/.env`), where it is mounted into the
container and remains intact across `make up`, `make rebuild`, and repeated
`./init.sh` runs. `init.sh` creates the file and its `APP_KEY` only when it is
missing; it never replaces an existing application configuration.

Update Laravel settings in the respective application `.env` file, then
recreate the affected service with `docker compose up -d --force-recreate
portal` or `docker compose up -d --force-recreate ingestion`. Portal workers
read the same `portal/.env`; recreate `event_consumer` and `trace_consumer`
after changing worker-relevant values. Keep secrets out of the infrastructure
repository's tracked `.env` file.

Do not share Laravel's `bootstrap/cache/config.php` between host PHP and the
containers: it can embed absolute host paths. The local Compose entrypoint
removes this cache before each application or worker starts, so Laravel rebuilds
it with container paths.

## Prerequisites

- Docker Desktop with Docker Compose
- Git and SSH access to `Dakoni4400/aftermath` and
  `Dakoni4400/aftermath-ingestion-api`

The PHP, Composer, Node.js, and Kafka client dependencies run inside Docker;
they do not need to be installed on the host.

## Getting started

Clone this repository, then run:

```bash
./init.sh
```

The setup script clones the two application repositories as siblings, creates
the `portal` and `ingestion` links, builds the PHP runtime, installs
dependencies, initializes application keys, starts the stack, resets and seeds
the portal database, and creates the `aftermath-events` Kafka topic.

Once complete, the local services are available at:

| Service | Address |
| --- | --- |
| Portal | http://localhost:8080 |
| Ingestion API | http://localhost:8081 |
| Kafka (host access) | `localhost:9092` |
| MySQL (host access) | `localhost:33060` |

## How the services work together

Docker Compose starts five services on the `aftermath` network:

```text
Client
  |
  v
ingestion :8081 -- POST /api/ingest/{projectId} --> Kafka: aftermath-events
                                                      |
                                                      v
portal consumer <------ php artisan kafka:consume ---+
  |
  +--> MySQL central database and tenant databases

portal :8080
```

The ingestion API validates each event, then publishes it with `projectId` as
the Kafka message key. The portal consumer dispatches messages by their event
`type`. Containers connect to Kafka at `kafka:29092`; tools running on the host
connect at `localhost:9092`.

The portal uses domain-based tenancy. Its central application schema lives in
`portal/database/migrations`, and every tenant has an independent schema from
`portal/database/migrations/tenant`. Create tenants through the portal's
provisioning command rather than inserting tenant records directly.

To visit a locally provisioned tenant, map its domain to the loopback address
and include the portal port in the URL:

```text
127.0.0.1 example.aftermath.test
```

Then open `http://example.aftermath.test:8080/login`. The local provisioning
command creates `admin@example.aftermath.test` with password `password`; do not
use those credentials outside local development.

## Testing event ingestion

Seed the portal and tenant databases to create a tenant and a project:

```bash
make artisan migrate:fresh
make artisan tenants:migrate-fresh
make artisan db:seed
```

Retrieve the seeded project's DSN. It contains the tenant ID and project ID,
separated by a colon:

```bash
make artisan tinker --execute='tenancy()->initialize(\App\Models\Tenant::first()); echo \App\Models\Tenant\Project::value("dsn");'
```

Send an event to the [ingestion API endpoint](http://localhost:8081/api/ingest/{dsn}),
replacing `<dsn>` with that value:

```bash
curl --request POST "http://localhost:8081/api/ingest/<dsn>" \
  --header "Content-Type: application/json" \
  --data '{
    "event_id": "11111111-1111-4111-8111-111111111111",
    "type": "exception",
    "timestamp": "2026-08-16T09:00:00Z",
    "environment": "local",
    "payload": {
      "message": "Test exception"
    }
  }'
```

The ingestion API publishes the event to Kafka, and the portal consumer stores
the event in the project tenant's database. Start the stack and consumer first
with `make up` if they are not already running.

## Everyday commands

Run commands from this repository.

```bash
# Start, stop, build, or rebuild the stack
make up
make down
make build
make rebuild

# Inspect services
make logs
make consumer-logs
make portal
make ingestion

# Initialize the Kafka topic if needed
make topic

# npm
make npm run dev
```

Use Compose directly for commands that take arguments:

```bash
# Portal database and tenant management
docker compose exec portal php artisan migrate:fresh --seed
docker compose exec portal php artisan tenants:migrate
docker compose exec portal php artisan tenant:provision example.aftermath.test --name="Example Ltd"

# Application tests
docker compose exec portal php artisan test
docker compose exec portal php artisan test --filter=ProvisionTenantTest
docker compose exec ingestion php artisan test
docker compose exec ingestion php artisan test --filter=ExampleTest

# Portal frontend assets
docker compose exec portal npm run dev
docker compose exec portal npm run build

# PHP formatting
docker compose exec portal ./vendor/bin/pint --test
docker compose exec ingestion ./vendor/bin/pint --test
```

## Configuration

The root `.env` defines local ports, the MySQL credentials, and the Docker
user/group IDs. The Compose file supplies internal Kafka settings for the
portal consumer and ingestion API. MySQL initializes the local `sail` user
with privileges needed to provision tenant databases.

Use `docker compose exec portal php artisan tenants:migrate-fresh` in addition
to central `migrate:fresh` when resetting tenant schemas; rebuilding the
central database alone does not recreate tenant databases.

## Azure Portal deployment and operation

This section is for an operator who has Azure Portal access but no local Azure
CLI, and whose Azure services have already been provisioned. It configures the
application layer using existing Azure Container Registry (ACR), Container Apps
Environment, MySQL Flexible Server, Azure Managed Redis, and Event Hubs
resources. It does not create those services or build the application images.

The Bicep templates in [`azure/`](azure/README.md) are the source of truth for
the resource names, container settings, and default values. Azure Portal's
custom-template editor accepts ARM JSON, not the Bicep source files directly;
do not attempt to upload `main.bicep` there. Use a CI/CD deployment or a
machine with the Bicep tooling to apply template changes. The Portal-only path
below is appropriate when the resources already exist.

### Before you start

You need at least **Contributor** on the resource group. You also need
permission to read ACR credentials, MySQL connection details, Redis access
keys, and Event Hubs shared-access keys. The following must already exist in
a region available to the subscription. The production Bicep parameters use
Germany West Central for Container Apps and Event Hubs, and Sweden Central for
MySQL and Managed Redis because the attempted Germany West Central provisioning
did not have capacity:

| Service | Required configuration |
| --- | --- |
| Container Apps Environment | Connected to its Log Analytics workspace |
| Container Registry | Admin user enabled, with `portal` and `ingestion` repositories containing the image tags to deploy |
| MySQL Flexible Server | Public network access enabled, a firewall rule allowing Azure services, and the `aftermath` database |
| Azure Managed Redis | The `default` database using TLS and access-key authentication |
| Event Hubs namespace | Standard tier, Kafka enabled, with `aftermath-events`, `aftermath-traces`, and a namespace-level shared access policy with **Send** and **Listen** claims |

The containers expose HTTP on port **80**. Each deployment also needs a Laravel
`APP_KEY`, for example a value generated by `php artisan key:generate
--show` in the Portal application repository. Do not reuse a development key
or paste any secret into a screenshot, a ticket, or a repository file.

Aftermath is domain-based multi-tenant: the Portal's central host must be
listed in `CENTRAL_DOMAINS`; every tenant host must resolve to the Portal
Container App and must not be included in that setting. Production configures
`app.getaftermath.dev` as the Portal central host and
`ingest.getaftermath.dev` as the Ingestion host. The Bicep deployment uses
generated Container App hostnames for other environments unless
`portalCentralDomain` and `ingestionDomain` are supplied.

### 1. Collect the existing-service values

Open the Azure Portal, select the resource group, then record these values.
Use the resource's **Overview**, **Access keys**, or **Shared access policies**
blade as indicated.

| Value | Portal location |
| --- | --- |
| ACR login server, admin username, and password | Container registry: **Overview** and **Access keys** |
| Portal and ingestion image references | ACR: **Repositories**; format: `<login-server>/portal:<tag>` and `<login-server>/ingestion:<tag>` |
| Container Apps Environment resource ID | Container Apps Environment: **Properties** |
| MySQL fully qualified domain name and administrator login | MySQL Flexible Server: **Overview** |
| MySQL administrator password | The secure password store used when the server was created |
| Redis hostname, port, and primary access key | Managed Redis: **Overview**, **Databases** (`default`), and **Access keys** |
| Event Hubs namespace name and primary connection string | Event Hubs Namespace: **Shared access policies**; select the policy with Send and Listen claims |

For Event Hubs Kafka, use `<namespace>.servicebus.windows.net:9093` as
`KAFKA_BROKERS`. Use the complete namespace connection string (beginning with
`Endpoint=sb://`) as the SASL password; do not use an Event Hub-specific
connection string. The applications use `SASL_SSL`, `PLAIN`, and
`$ConnectionString` as the SASL username.

### 2. Create the two web Container Apps

In the resource group, select **Create** > **Container App**. Select the
existing Container Apps Environment, choose the ACR image, and authenticate
with the ACR admin username and password. Create one app for `portal` and one
for `ingestion`; enable **Ingress**, set it to **External**, and set **Target
port** to `80`. Do not enable insecure HTTP.

On each app's **Containers** > **Environment variables** page, add the
following. Enter values marked **Secret** through the secret-value UI and
reference their secret names from the environment variable; never use plaintext
environment variables for them.

| Name | Value |
| --- | --- |
| `APP_ENV` | `production` |
| `APP_DEBUG` | `false` |
| `APP_KEY` | Secret: the generated Laravel key |
| `APP_URL` | Portal: `https://app.getaftermath.dev`; Ingestion: `https://ingest.getaftermath.dev` |
| `CENTRAL_DOMAINS` | Portal only: `app.getaftermath.dev`; comma-separate values only when multiple central hosts are intentional |
| `DB_CONNECTION` | `mysql` |
| `DB_HOST` | MySQL FQDN |
| `DB_PORT` | `3306` |
| `DB_DATABASE` | `aftermath` (or the existing database name) |
| `DB_USERNAME` | MySQL administrator login |
| `DB_PASSWORD` | Secret: MySQL administrator password |
| `REDIS_CLIENT` | `phpredis` |
| `REDIS_HOST` | Redis hostname |
| `REDIS_PORT` | Redis database port |
| `REDIS_PASSWORD` | Secret: Redis primary access key |
| `KAFKA_BROKERS` | `<namespace>.servicebus.windows.net:9093` |
| `KAFKA_SECURITY_PROTOCOL` | `SASL_SSL` |
| `KAFKA_SASL_MECHANISM` | `PLAIN` |
| `KAFKA_SASL_USERNAME` | `$ConnectionString` |
| `KAFKA_SASL_PASSWORD` | Secret: Event Hubs namespace connection string |

For **ingestion** only, also add `KAFKA_TOPIC_EVENTS=aftermath-events` and
`KAFKA_TOPIC_TRACES=aftermath-traces`. Set the Portal minimum replicas to `1`
and maximum to `3`; set Ingestion to `1` and `5`, respectively.

### Tenant domain routing

For each tenant hostname, add a custom domain to the **Portal** Container App
through **Custom domains** in Azure Portal and complete the shown DNS ownership
and certificate validation steps. Point the tenant's DNS record to the Portal
app as instructed by the Portal. Do not add tenant hostnames to
`CENTRAL_DOMAINS`: the tenancy middleware uses their `Host` header to identify
the tenant and connect to that tenant's database.

Bind `app.getaftermath.dev` to the Portal app and
`ingest.getaftermath.dev` to the Ingestion app. Portal uses
`app.getaftermath.dev` for both `APP_URL` and `CENTRAL_DOMAINS`; do not include
`ingest.getaftermath.dev` or tenant domains in `CENTRAL_DOMAINS`. The generated
`*.azurecontainerapps.io` hostnames are used when no custom domains are
configured.

### 3. Create the consumers and migration jobs

Create two further Container Apps in the same environment using the same
Portal image, ACR credentials, secrets, and common environment variables as
the Portal web app. Do not configure ingress. Set each to one minimum and one
maximum replica, then override the container command:

| App | Command | Arguments |
| --- | --- | --- |
| Event consumer | `php` | `artisan`, `kafka:consume-events` |
| Trace consumer | `php` | `artisan`, `kafka:consume-traces` |

Create a **Container App Job** for migrations in the same environment, using
the Portal image and the same secrets/environment variables. Select **Manual**
as the trigger type, set parallelism and replica completion count to `1`,
timeout to `1800` seconds, and retry limit to `1`. Its command is `php` and
its arguments are `artisan`, `migrate`, `--force`.

Create a second, otherwise identical, manual job named
`<prefix>-<environment>-tenants-migrate`. Its command is `php` and its
arguments are `artisan`, `tenants:migrate`. This command applies the Portal
image's `database/migrations/tenant` migrations to every provisioned tenant
database, using the production-safe `--force` setting defined by
`portal/config/tenancy.php`.

After every Portal deployment that contains database migrations, first start
the central migration job and wait for it to succeed, then start the tenant
migration job and wait for it to succeed before serving traffic that requires
the new schema. This order ensures the central tenant registry is current
before each tenant database is migrated.

### 4. Verify and operate

Open each web app's **Overview** page and use its application URL. The Portal
and Ingestion revisions must both become healthy. On each consumer's
**Revisions and replicas** page, confirm one running replica, then use
**Log stream** or the environment's Log Analytics workspace to investigate
restart loops or Kafka authentication errors.

For a release, first ensure the new tags are present in ACR, then update the
affected Container App or Job image in **Containers** and save a new revision.
Run both migration jobs for Portal releases, confirm the consumer replicas are
healthy, and only then retire the prior revision. Keep the ACR admin
credentials and all application secrets in a dedicated secret store and rotate
them by adding a new secret value and creating a revision.
