#!/bin/bash
PROJECT_DIR="../ai_assistant"

echo "🚀 Начинаем процесс эджекции (выгрузки) проекта в автономный режим..."

# 1. Копируем актуальные секреты из bundle в проект
echo "📦 Перенос секретов..."
cp .env "$PROJECT_DIR/.env"

# 2. Переключаем режим работы бэкенда на автономный (env)
echo "⚙️ Переключение в режим managed_by=env..."
echo -e "\n# Автономный режим (после eject)" >> "$PROJECT_DIR/.env"
echo "SECRETS_SOURCE=env" >> "$PROJECT_DIR/.env"
echo "MANAGED_BY=env" >> "$PROJECT_DIR/.env"

# 3. Создаем автономный docker-compose.yml для проекта
echo "📝 Создание docker-compose.standalone.yml..."
cat > "$PROJECT_DIR/docker-compose.standalone.yml" << 'COMPOSE_EOF'
services:
  backend:
    build: ./backend
    container_name: ai-assistant-backend-standalone
    ports:
      - "8000:8000"
    env_file: .env
    restart: unless-stopped

  frontend:
    build: ./frontend
    container_name: ai-assistant-frontend-standalone
    ports:
      - "5173:5173"
    env_file: .env
    depends_on:
      - backend
    restart: unless-stopped
COMPOSE_EOF

echo "✅ Проект успешно выгружен в автономный режим!"
echo "Теперь он может работать независимо от ai-platform-bundle."
echo ""
echo "ИНСТРУКЦИЯ ПО ЗАПУСКУ:"
echo "1. cd ../ai_assistant"
echo "2. docker compose -f docker-compose.standalone.yml up -d --build"
