#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")"

echo "📦 Cloning repositories"
./scripts/clone-repos.sh

echo "🔗 Creating symlinks"
./scripts/init-links.sh

echo "🐳 Building PHP runtime"
docker compose build portal

echo "📦 Installing Portal dependencies"
docker compose run --rm portal composer install

echo "📦 Installing Ingestion dependencies"
docker compose run --rm ingestion composer install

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