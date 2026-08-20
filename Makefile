up:
	docker compose up -d

down:
	docker compose down

build:
	docker compose build

rebuild:
	docker compose build --no-cache
	docker compose up -d

restart:
	docker compose down
	docker compose build
	docker compose up -d

logs:
	docker compose logs -f

portal:
	docker compose exec portal bash

ingestion:
	docker compose exec ingestion bash

event-consumer-logs:
	docker compose logs -f event_consumer

trace-consumer-logs:
	docker compose logs -f trace_consumer

artisan:
	docker compose exec portal php artisan $(filter-out $@,$(MAKECMDGOALS))

ingestion-artisan:
	docker compose exec ingestion php artisan $(filter-out $@,$(MAKECMDGOALS))

topic:
	docker compose exec kafka \
		/opt/kafka/bin/kafka-topics.sh \
		--create \
		--if-not-exists \
		--bootstrap-server kafka:29092 \
		--topic aftermath-events \
		--partitions 3 \
		--replication-factor 1

npm:
	docker compose exec portal npm $(filter-out $@,$(MAKECMDGOALS))

optimize:
	docker compose exec portal php artisan optimize