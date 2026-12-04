#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# AIA CLI (AI Agent Infrastructure)
# Управление инфраструктурной оболочкой для AI-агентов
# ==============================================================================

# Определение путей (с поддержкой симлинков)
if [ -L "${BASH_SOURCE[0]}" ]; then
    SCRIPT_PATH="$(readlink "${BASH_SOURCE[0]}")"
else
    SCRIPT_PATH="${BASH_SOURCE[0]}"
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
BUNDLE_DIR="$(dirname "$SCRIPT_DIR")"
COMPOSE_FILE="$BUNDLE_DIR/docker-compose.yml"
OVERRIDES_DIR="$BUNDLE_DIR/overrides"
DOCS_DIR="$BUNDLE_DIR/docs"
PROJECTS_ROOT="${PROJECTS_ROOT:-/Users/andrejabramov/Desktop/projects}"

# Цвета для вывода
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'
NC=$'\033[0m' # No Color

# ==============================================================================
# Вспомогательные функции
# ==============================================================================

print_error() {
    echo -e "${RED}Ошибка: $1${NC}" >&2
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

# Извлечение токена DSH (macOS-safe: без grep -P)
get_dsh_token() {
    local token=""
    # Пробуем имя сервиса docker4ai, затем dsh (на случай разных имен в compose)
    for service in docker4ai dsh; do
        token=$(docker logs "$service" 2>&1 | grep -oE 'token=[^&[:space:]]+' | head -n 1 | sed 's/token=//' || true)
        if [ -n "$token" ]; then
            echo "$token"
            return 0
        fi
    done
    echo "pending"
}

# Вывод итогового сообщения после start / attach
print_startup_message() {
    local project_name="${1:-base}"
    local token
    token=$(get_dsh_token)
    
    echo ""
    print_success "Infrastructure started"
    if [ "$token" = "pending" ]; then
        echo -e "${YELLOW}🔗 DeepSeek Harness: http://127.0.0.1:3080/ (токен появится в логах после инициализации)${NC}"
    else
        echo -e "🔗 DeepSeek Harness: ${BLUE}http://127.0.0.1:3080/?token=${token}${NC}"
    fi
    echo -e "📂 Workspace: /workspace/${project_name}"
    echo -e "💡 Run '${BLUE}aia dsh-help${NC}' for setup instructions"
    echo ""
}

# Проверка существования оверлея проекта
check_project_override() {
    local project="$1"
    local override_file="$OVERRIDES_DIR/${project}.yml"
    if [ ! -f "$override_file" ]; then
        print_error "Файл оверлея не найден: $override_file"
        print_info "Доступные проекты:"
        ls -1 "$OVERRIDES_DIR"/*.yml 2>/dev/null | xargs -n1 basename | sed 's/\.yml$//' || echo "  (нет доступных оверлеев)"
        exit 1
    fi
}

# ==============================================================================
# Команды CLI
# ==============================================================================

cmd_help() {
    cat << EOF
${BLUE}AIA CLI${NC} – управление инфраструктурной оболочкой для AI-агентов

${YELLOW}Использование:${NC}
  aia <команда> [аргументы]

${GREEN}Основные команды:${NC}
  start                   Запустить базовую инфраструктуру (без проектов-гостей)
  stop                    Остановить все контейнеры и удалить орфанов
  attach <project>        Подключить проект-гость (mount + запуск сервисов)
  detach <project>        Отключить проект-гость и остановить его сервисы
  use-creds <project>     Обновить креды в secrets-proxy из .env проекта
  dsh-help                Показать справку по настройке DeepSeek Harness
  help                    Показать эту справку
  url                     Показать ссылку на DSH с токеном
  audit [N]               Показать последние N событий аудита (по умолчанию 50)

${YELLOW}Примеры:${NC}
  aia start
  aia attach ai_assistant
  aia use-creds ai_assistant
  aia detach ai_assistant
  aia dsh-help
EOF
}

cmd_start() {
    print_info "Запуск базовой инфраструктуры..."
    docker compose -f "$COMPOSE_FILE" up -d
    print_startup_message "base"
}

cmd_stop() {
    print_info "Остановка всех контейнеров..."
    docker compose -f "$COMPOSE_FILE" down --remove-orphans
    # Дополнительная очистка, если какие-то контейнеры застряли вне compose
    docker rm -f ai-platform-bundle-infra-proxy-1 ai-platform-bundle-audit-logger-1 2>/dev/null || true
    print_success "Инфраструктура остановлена"
}

cmd_attach() {
    if [ $# -lt 1 ]; then
        print_error "Укажите имя проекта. Использование: aia attach <project>"
        exit 1
    fi
    local project="$1"
    check_project_override "$project"
    
    print_info "Подключение проекта: $project..."
    docker compose -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/${project}.yml" up -d
    print_startup_message "$project"
}

cmd_detach() {
    if [ $# -lt 1 ]; then
        print_error "Укажите имя проекта. Использование: aia detach <project>"
        exit 1
    fi
    local project="$1"
    check_project_override "$project"
    
    print_info "Отключение проекта: $project..."
    docker compose -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/${project}.yml" down --remove-orphans
    print_success "Проект $project отключен"
}

cmd_use_creds() {
    if [ $# -lt 1 ]; then
        print_error "Укажите имя проекта. Использование: aia use-creds <project>"
        exit 1
    fi
    local project="$1"
    local project_env="$PROJECTS_ROOT/${project}/.env"
    local bundle_env="$BUNDLE_DIR/.env"

    if [ ! -f "$project_env" ]; then
        print_error "Файл .env не найден для проекта: $project_env"
        print_info "Убедитесь, что проект находится в $PROJECTS_ROOT"
        exit 1
    fi

    print_info "Обновление кредов для проекта: $project..."
    
    # Копируем специфичные переменные, если они есть в .env проекта
    local vars_to_copy=("TODOIST_API_TOKEN" "MCP_TOKEN" "POLZA_API_KEY" "PROXY_KEY")
    local updated=false

    for var in "${vars_to_copy[@]}"; do
        local value
        value=$(grep -E "^${var}=" "$project_env" | cut -d '=' -f2- || true)
        if [ -n "$value" ]; then
            # Удаляем старое значение и добавляем новое
            sed -i.bak "/^${var}=/d" "$bundle_env"
            echo "${var}=${value}" >> "$bundle_env"
            rm -f "${bundle_env}.bak"
            updated=true
            print_info "  Обновлено: $var"
        fi
    done

    if [ "$updated" = true ]; then
        print_info "Перезапуск secrets-proxy для применения новых кредов..."
        docker compose -f "$COMPOSE_FILE" restart secrets-proxy
        print_success "Креды успешно обновлены и применены"
    else
        print_info "Ни одна из целевых переменных не найдена в .env проекта. Ничего не изменено."
    fi
}

cmd_dsh_help() {
    local help_file="$DOCS_DIR/dsh-help.md"
    if [ -f "$help_file" ]; then
        if command -v less &> /dev/null; then
            less "$help_file"
        else
            cat "$help_file"
        fi
    else
        print_error "Файл справки не найден: $help_file"
        print_info "Сначала создайте docs/dsh-help.md"
    fi
}

cmd_url() {
    local token
    token=$(get_dsh_token)
    
    if [ "$token" = "pending" ] || [ -z "$token" ]; then
        print_error "Токен ещё не готов. Подожди 10-20 секунд и повтори."
        print_info "Или проверь логи: docker logs docker4ai 2>&1 | tail -20"
        exit 1
    fi
    
    echo "http://127.0.0.1:3080/?token=${token}"
}

cmd_audit() {
    local lines="${1:-50}"
    local log_file="$BUNDLE_DIR/logs/audit.jsonl"
    
    if [ ! -f "$log_file" ]; then
        print_error "Файл аудита не найден: $log_file"
        print_info "Проверь, что audit-logger запущен: aia ps"
        exit 1
    fi
    
    echo -e "${BLUE}Последние $lines событий аудита:${NC}"
    echo ""
    tail -n "$lines" "$log_file" | while IFS= read -r line; do
        if command -v jq &> /dev/null; then
            echo "$line" | jq -c '{timestamp: .timestamp, service: .service, action: .action, status: .status}' 2>/dev/null || echo "$line"
        else
            echo "$line"
        fi
    done
}

# ==============================================================================
# Диспетчер команд
# ==============================================================================

main() {
    if [ $# -eq 0 ]; then
        cmd_help
        exit 0
    fi

    local command="$1"
    shift

    case "$command" in
        start)
            cmd_start "$@"
            ;;
        stop)
            cmd_stop "$@"
            ;;
        attach)
            cmd_attach "$@"
            ;;
        detach)
            cmd_detach "$@"
            ;;
        use-creds)
            cmd_use_creds "$@"
            ;;
        dsh-help)
            cmd_dsh_help "$@"
            ;;
	    url)
            cmd_url "$@"
            ;;
        audit)
            cmd_audit "$@"
            ;;
        help|--help|-h)
            cmd_help
            ;;
        *)
            print_error "Неизвестная команда: $command"
            echo "Используйте 'aia help' для списка команд"
            exit 1
            ;;
    esac
}

main "$@"