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
