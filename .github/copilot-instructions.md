# Aftermath Infrastructure

## Repository boundaries

This repository orchestrates the local environment; it does not vendor the two
Laravel applications. `portal` and `ingestion` are ignored symlinks created by
`scripts/init-links.sh`, pointing to sibling clones `../aftermath` and
`../aftermath-ingestion-api`. Run `./init.sh` from this repository to clone,
link, install, build, start, migrate, seed, and create the Kafka topic.

Make application-code changes in the linked application's repository and
commit them there. Keep Compose services, bootstrap scripts, shared networking,
and local infrastructure changes in this repository.

## Commands

Run these from the infrastructure repository after starting the stack with
`make up`:

| Task | Command |
| --- | --- |
| Build or rebuild services | `make build` / `make rebuild` |
| Stop services | `make down` |
| Follow all logs / consumer logs | `make logs` / `make consumer-logs` |
| Open a portal or ingestion shell | `make portal` / `make ingestion` |
| Run portal migrations and seeders | `docker compose exec portal php artisan migrate:fresh --seed` |
| Run a portal Artisan command | `docker compose exec portal php artisan <command>` |
| Run an ingestion Artisan command | `docker compose exec ingestion php artisan <command>` |
| Create the `aftermath-events` topic | `make topic` |
| Build portal frontend assets | `docker compose exec portal npm run build` |
| Run the portal Vite watcher | `docker compose exec portal npm run dev` |
| Run all portal tests | `docker compose exec portal php artisan test` |
| Run all ingestion tests | `docker compose exec ingestion php artisan test` |
| Run one portal test class or file | `docker compose exec portal php artisan test --filter=ProvisionTenantTest` or `docker compose exec portal php artisan test tests/Feature/ProvisionTenantTest.php` |
| Run one ingestion test | `docker compose exec ingestion php artisan test --filter=ExampleTest` |
| Check PHP formatting | `docker compose exec portal ./vendor/bin/pint --test` and `docker compose exec ingestion ./vendor/bin/pint --test` |
| Apply PHP formatting | `docker compose exec portal ./vendor/bin/pint` or `docker compose exec ingestion ./vendor/bin/pint` |

Both PHP applications use PHPUnit with an in-memory SQLite test database.
The portal's frontend is Vite/Tailwind; no JavaScript test or lint script is
defined. The Docker PHP 8.3 image installs `rdkafka`, so use the Compose
services for Kafka-dependent work rather than the host PHP runtime.

## Architecture

Docker Compose runs five services on the `aftermath` network:

- **portal** is the Laravel web application at `http://localhost:8080`.
  It is domain-based multi-tenant through `stancl/tenancy`: central routes are
  registered from `portal/routes/web.php`, while tenant routes belong in
  `portal/routes/tenant.php` behind tenancy initialization and central-domain
  protection middleware. The central schema uses
  `portal/database/migrations`; each tenant database uses
  `portal/database/migrations/tenant`.
- **ingestion** is the Laravel HTTP API at `http://localhost:8081`. Its
  `POST /api/ingest/{projectId}` endpoint validates an event and publishes it
  to Kafka.
- **kafka** exposes `localhost:9092` to the host and `kafka:29092` to
  containers. The `consumer` service runs the portal's long-running
  `php artisan kafka:consume` command against the `aftermath-events` topic.
- **mysql** hosts the portal central database and dynamically provisioned
  tenant databases.

The event path is ingestion `EventRequest` validation -> `KafkaEventPublisher`
(message key is `projectId`) -> `aftermath-events` -> portal `KafkaConsumer` ->
`ProcessIncomingEvent` -> the handler selected by `type`. Keep the ingestion
and portal `EventType` enums and the validated event shape compatible when
adding event kinds. Container services must use `KAFKA_BROKERS=kafka:29092`;
host commands default to `localhost:9092`.

## Project-specific conventions

- Create tenant-facing routes only in `portal/routes/tenant.php`; central
  routes remain in `portal/routes/web.php`. Do not bypass
  `InitializeTenancyByDomain` or `PreventAccessFromCentralDomains`.
- Tenant provisioning must go through `ProvisionTenant` or
  `tenant:provision`, which creates the tenant record/database, migrates it,
  attaches its domain, and creates its initial user. Do not create tenant
  models directly.
- Central migrations and tenant migrations are independent. `migrate:fresh`
  resets only the central schema; use `tenants:migrate-fresh` when a tenant
  schema also needs rebuilding.
- Kafka event types are backed string enums. Validate input in the ingestion
  `FormRequest`, publish through `KafkaEventPublisher`, and add the matching
  portal dispatch/handler branch for each newly supported type.
- Use the root Makefile for its fixed Compose shortcuts (`up`, `down`, `build`,
  shells, logs, and topic creation). Run Artisan and npm commands directly
  through `docker compose exec` so command arguments are preserved.
