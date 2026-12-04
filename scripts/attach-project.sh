#!/bin/bash
PROJECT=$1
if [ -z "$PROJECT" ]; then
  echo "Использование: ./scripts/attach-project.sh <имя_проекта>"
  echo "Доступные проекты: ai-assistant"
  exit 1
fi

OVERRIDE_FILE="overrides/${PROJECT}.yml"
if [ ! -f "$OVERRIDE_FILE" ]; then
  echo "Ошибка: файл $OVERRIDE_FILE не найден."
  exit 1
fi

echo "Подключение проекта: $PROJECT..."
docker compose -f docker-compose.yml -f "$OVERRIDE_FILE" up -d --build
echo "✅ Проект $PROJECT успешно подключен и запущен."
