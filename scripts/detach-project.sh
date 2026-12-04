#!/bin/bash
PROJECT=$1
if [ -z "$PROJECT" ]; then
  echo "Использование: ./scripts/detach-project.sh <имя_проекта>"
  exit 1
fi

OVERRIDE_FILE="overrides/${PROJECT}.yml"
echo "Отключение проекта: $PROJECT..."
docker compose -f docker-compose.yml -f "$OVERRIDE_FILE" down
echo "✅ Проект $PROJECT отключен. Сервисы обеспечения продолжают работать."
