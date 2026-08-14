#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")"

echo "📦 Cloning repositories"
./scripts/clone-repos.sh

echo "🔗 Creating symlinks"
./scripts/init-links.sh

echo "🐳 Building PHP runtime"
docker compose build portal

echo "📦 Setting up Portal laravel"
docker compose run --rm portal composer install
docker compose run --rm portal npm install
docker compose run --rm portal cp .env.example .env
docker compose run --rm portal php artisan key:generate

echo "📦 Setting up Ingestion laravel"
docker compose run --rm ingestion composer install
docker compose run --rm ingestion cp .env.example .env
docker compose run --rm ingestion php artisan key:generate

echo "🚀 Starting infrastructure"
docker compose up -d

echo "🗄️ Migrating database"
docker compose exec portal php artisan migrate:fresh --seed

echo "📡 Initializing Kafka"
./scripts/init-kafka.sh

echo ""
echo "✅ Aftermath development environment ready"
echo ""
echo "Portal:    http://localhost:8080"
echo "Ingestion: http://localhost:8081"
echo ""
echo "Run make npm run dev to start the portal frontend watcher while developing."