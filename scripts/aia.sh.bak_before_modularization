#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# AIA CLI (AI Agent Infrastructure)
# Управление инфраструктурной оболочкой для AI-агентов
# ==============================================================================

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

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'
NC=$'\033[0m'

print_error() { echo -e "${RED}Ошибка: $1${NC}" >&2; }
print_success() { echo -e "${GREEN}✅ $1${NC}"; }
print_info() { echo -e "${BLUE}ℹ️  $1${NC}"; }
print_warning() { echo -e "${YELLOW}⚠️  $1${NC}"; }

# Умное извлечение токена: ищет любой запущенный *-dsh контейнер
get_dsh_token() {
    local target_container="${1:-}"
    if [ -z "$target_container" ]; then
        target_container=$(docker ps --format '{{.Names}}' --filter "name=-dsh$" | head -n 1)
    fi

    if [ -z "$target_container" ]; then
        echo "no_container"
        return 1
    fi

    # Проверяем, работает ли контейнер
    local status
    status=$(docker inspect --format='{{.State.Status}}' "$target_container" 2>/dev/null || echo "unknown")
    if [ "$status" != "running" ]; then
        echo "not_running"
        return 1
    fi

    # Ищем токен в логах
    local token
    token=$(docker logs "$target_container" 2>&1 | grep -oE 'token=[^&[:space:]]+' | head -n 1 | sed 's/token=//' || true)
    
    if [ -n "$token" ]; then
        echo "$token"
        return 0
    fi
    
    # Если контейнер работает, но токена нет — значит аутентификация отключена
    echo "no_auth"
    return 0
}

print_startup_message() {
    local project_name="${1:-base}"
    local offset="${2:-0}"
    local port=$((3080 + offset))
    local token
    token=$(get_dsh_token)
    
    echo ""
    print_success "Infrastructure started"
    if [ "$token" = "pending" ]; then
        echo -e "${YELLOW}🔗 DeepSeek Harness: http://127.0.0.1:${port}/ (токен появится в логах после инициализации)${NC}"
    elif [ "$token" = "no_auth" ]; then
        echo -e "🔗 DeepSeek Harness: ${BLUE}http://127.0.0.1:${port}/${NC}"
    else
        echo -e "🔗 DeepSeek Harness: ${BLUE}http://127.0.0.1:${port}/?token=${token}${NC}"
    fi
    echo -e "📂 Workspace: /workspace/${project_name}"
    echo -e "💡 Run '${BLUE}aia dsh-help${NC}' for setup instructions"
    echo ""
}

find_free_offset() {
    local offset=0
    local max_offset=20
    
    while [ $offset -le $max_offset ]; do
        local port_dsh=$((3080 + offset))
        local port_secrets=$((8090 + offset))
        local port_infra=$((8001 + offset))
        local port_audit=$((8002 + offset))

        if ! nc -z 127.0.0.1 "$port_dsh" 2>/dev/null && \
           ! nc -z 127.0.0.1 "$port_secrets" 2>/dev/null && \
           ! nc -z 127.0.0.1 "$port_infra" 2>/dev/null && \
           ! nc -z 127.0.0.1 "$port_audit" 2>/dev/null; then
            echo "$offset"
            return 0
        fi
        offset=$((offset + 1))
    done
    
    print_error "Не удалось найти свободный набор портов (проверено offset 0..$max_offset)"
    return 1
}

export_dsh_env() {
    local mode="$1"
    local offset="$2"
    local proj_name="$3"
    export DSH_PORT=$((3080 + offset))
    export SECRETS_PROXY_PORT=$((8090 + offset))
    export INFRA_PROXY_PORT=$((8001 + offset))
    export AUDIT_LOGGER_PORT=$((8002 + offset))
    export COMPOSE_PROJECT_NAME="$proj_name"
}
# ==============================================================================
# STATE MANAGEMENT & SAFETY CHECKS
# ==============================================================================
detect_running_stacks() {
  docker ps --format '{{.Names}}' 2>/dev/null | \
    grep -E '^(ai-platform|aia-platform|.+)-(dsh|infra-proxy|audit-logger|secrets-proxy)$' | \
    sed -E 's/-(dsh|infra-proxy|audit-logger|secrets-proxy)$//' | \
    sort -u || true
}

classify_stack() {
  local name="$1"
  if [[ "$name" == "ai-platform" || "$name" == "aia-platform" ]]; then
    echo "base"
  else
    echo "project"
  fi
}

stop_stack() {
  local project_name="$1"
  print_info "Останавливаем стек: $project_name"
  
  # Сначала пытаемся остановить через docker compose
  docker compose -p "$project_name" -f "$BUNDLE_DIR/docker-compose.yml" down --remove-orphans 2>&1 || true
  
  # Fallback: если контейнеры всё ещё работают, удаляем их напрямую
  local remaining_containers
  remaining_containers=$(docker ps -aq --filter "name=${project_name}-" 2>/dev/null || true)
  if [ -n "$remaining_containers" ]; then
    print_warning "Контейнеры всё ещё работают, применяю принудительную остановку..."
    docker rm -f $remaining_containers 2>&1 || true
  fi
}

check_state_or_warn() {
  local command_name="$1"
  local force_flag="$2"

  local stacks_str
  stacks_str=$(detect_running_stacks)

  if [ -z "$stacks_str" ]; then
    return 0
  fi

  local first_base_stack=""
  local project_stacks_count=0

  for stack in $stacks_str; do
    local type=$(classify_stack "$stack")
    if [[ "$type" == "base" ]]; then
      if [ -z "$first_base_stack" ]; then
        first_base_stack="$stack"
      fi
    else
      project_stacks_count=$((project_stacks_count + 1))
    fi
  done

  case "$command_name" in
    "attach")
      if [ -n "$first_base_stack" ]; then
        print_warning "Обнаружен работающий базовый стек: $first_base_stack"
        echo "    Это режим нулевого цикла, который может мешать работе проектов."
        echo ""
        echo "    Варианты:"
        echo "    [1] Остановить базовый стек и продолжить (рекомендуется)"
        echo "    [2] Запустить проект на следующем свободном offset"
        echo "    [3] Отменить"
        echo ""
        if [[ "$force_flag" == "yes" ]]; then
          print_info "--force: автоматически выбран вариант 1"
          stop_stack "$first_base_stack"
          return 0
        fi
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
          1) stop_stack "$first_base_stack"; return 0 ;;
          2) return 0 ;;
          3) print_error "Отменено"; return 1 ;;
          *) print_error "Неверный выбор"; return 1 ;;
        esac
      fi
      ;;
    "stop")
      if [[ $project_stacks_count -gt 0 ]]; then
        print_warning "Обнаружены работающие проектные стеки"
        echo ""
        if [[ "$force_flag" == "yes" ]]; then
          print_info "--force: останавливаем все стеки"
          return 0
        fi
        echo "    Варианты:"
        echo "    [1] Остановить все стеки (рекомендуется)"
        echo "    [2] Остановить только базовый стек"
        echo "    [3] Отменить"
        echo ""
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
          1) return 0 ;;
          2) print_info "Режим остановки только базового стека"; return 2 ;;
          3) print_error "Отменено"; return 1 ;;
          *) print_error "Неверный выбор"; return 1 ;;
        esac
      fi
      ;;
    "start")
      if [[ $project_stacks_count -gt 0 ]]; then
        print_error "Запуск базового контейнера при работающих проектных контейнерах не предусмотрен."
        print_info "Сначала выполните 'aia stop', чтобы остановить все стеки, или используйте 'aia attach' для работы с проектом."
        return 1
      fi
      ;;
  esac
  return 0
}


cmd_help() {
    cat << EOF
${BLUE}AIA CLI${NC} – управление инфраструктурной оболочкой для AI-_agents

${YELLOW}Использование:${NC}
  aia [--force] <команда> [аргументы]

${GREEN}Основные команды:${NC}
  start                   Запустить базовую инфраструктуру (редко)
  stop                    Остановить контейнеры (спросит о проектных стеках)
  attach --path <path>    Подключить проект (автоматически ищет offset)
  detach --path <path>    Отключить проект
  use-creds <project>     Обновить креды в secrets-proxy из .env проекта
  dsh-help                Показать справку по настройке DeepSeek Harness
  help                    Показать эту справку
  url [--all]             Показать ссылку на DSH (или таблицу всех URL)
  audit [N]               Показать последние N событий аудита

${YELLOW}Глобальные флаги:${NC}
  --force, -f             Автоматически выбирать рекомендуемое действие
                          в интерактивных prompts (зависит от команды)

${YELLOW}Примеры:${NC}
  aia attach --path /Users/.../projects/skill_processor
  aia attach --path /Users/.../projects/skill_processor --force
  aia url --all
  aia stop --force
EOF
}

cmd_start() {
    local mode="full"
    local port_offset=0
    local force_flag="${FORCE_FLAG:-no}"

    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --mode|-m) mode="$2"; shift 2 ;;
            --port-offset|-o) port_offset="$2"; shift 2 ;;
            *) print_error "Неизвестный аргумент: $1"; exit 1 ;;
        esac
    done

    check_state_or_warn "start" "$force_flag"
    if [[ $? -ne 0 ]]; then exit 1; fi

    export_dsh_env "$mode" "$port_offset" "ai-platform"
    print_info "Запуск инфраструктуры в режиме: $mode (порт +$port_offset)..."
    docker compose -f "$COMPOSE_FILE" up -d
    print_startup_message "base" "$port_offset"
}

cmd_stop() {
    local force_flag="${FORCE_FLAG:-no}"
    local stacks_str
    stacks_str=$(detect_running_stacks)

    if [ -z "$stacks_str" ]; then
        print_info "Нет запущенных стеков AIA."
        return 0
    fi

    local -a base_stacks=()
    local -a project_stacks=()

    for stack in $stacks_str; do
        local type=$(classify_stack "$stack")
        if [[ "$type" == "base" ]]; then
            base_stacks+=("$stack")
        else
            project_stacks+=("$stack")
        fi
    done

    local base_count=${#base_stacks[@]}
    local project_count=${#project_stacks[@]}

    # Режим --force: просто останавливаем всё без вопросов
    if [[ "$force_flag" == "yes" ]]; then
        print_info "--force: останавливаем все запущенные стеки"
        for stack in "${base_stacks[@]}"; do stop_stack "$stack"; done
        for stack in "${project_stacks[@]}"; do stop_stack "$stack"; done
        print_success "Инфраструктура остановлена"
        return 0
    fi

    # Сценарий 1: Запущены и базовый, и проектные стеки
    if [[ $base_count -gt 0 ]] && [[ $project_count -gt 0 ]]; then
        print_warning "Обнаружены работающие проектные и базовый стеки"
        echo "    Варианты:"
        echo "    [1] Остановить все стеки (базовый и проектные)"
        echo "    [2] Остановить только базовый стек"
        echo "    [3] Отменить"
        echo ""
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
            1)
                for stack in "${base_stacks[@]}"; do stop_stack "$stack"; done
                for stack in "${project_stacks[@]}"; do stop_stack "$stack"; done
                ;;
            2)
                for stack in "${base_stacks[@]}"; do stop_stack "$stack"; done
                ;;
            *)
                print_error "Отменено"
                return 0
                ;;
        esac

    # Сценарий 2: Запущены только проектные стеки (один или несколько)
    elif [[ $project_count -gt 0 ]]; then
        print_warning "Обнаружены работающие проектные стеки:"
        for stack in "${project_stacks[@]}"; do echo "    - $stack"; done
        echo ""
        echo "    Варианты:"
        echo "    [1] Остановить все проектные стеки"
        echo "    [2] Остановить конкретный проектный стек"
        echo "    [3] Отменить"
        echo ""
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
            1)
                for stack in "${project_stacks[@]}"; do stop_stack "$stack"; done
                ;;
            2)
                echo "    Доступные проектные стеки:"
                local i=1
                for stack in "${project_stacks[@]}"; do
                    echo "    [$i] $stack"
                    i=$((i + 1))
                done
                echo ""
                read -p "    Введите номер стека для остановки: " proj_choice
                if [[ "$proj_choice" =~ ^[0-9]+$ ]] && [[ $proj_choice -ge 1 ]] && [[ $proj_choice -le $project_count ]]; then
                    local target_stack="${project_stacks[$((proj_choice - 1))]}"
                    stop_stack "$target_stack"
                else
                    print_error "Неверный выбор. Отменено."
                    return 0
                fi
                ;;
            *)
                print_error "Отменено"
                return 0
                ;;
        esac

    # Сценарий 3: Запущен только базовый стек
    elif [[ $base_count -gt 0 ]]; then
        print_warning "Обнаружен работающий базовый стек: ${base_stacks[0]}"
        echo ""
        read -p "    Остановить его? (y/N): " choice
        if [[ "$choice" == "y" || "$choice" == "Y" ]]; then
            for stack in "${base_stacks[@]}"; do stop_stack "$stack"; done
        else
            print_error "Отменено"
            return 0
        fi
    fi

    print_success "Инфраструктура остановлена"
}

cmd_attach() {
    local path=""
    local mode="full"
    local port_offset=0
    local force_flag="${FORCE_FLAG:-no}" 

    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --path) path="$2"; shift 2 ;;
            --mode|-m) mode="$2"; shift 2 ;;
            --port-offset|-o) port_offset="$2"; shift 2 ;;
            *) print_error "Неизвестный аргумент: $1"; exit 1 ;;
        esac
    done

    if [ -z "$path" ]; then
        print_error "Укажите путь к проекту. Использование: aia attach --path /полный/путь/к/проекту"
        exit 1
    fi

    if [ ! -d "$path" ]; then
        print_error "Директория не существует: $path"
        exit 1
    fi

    # ПРОВЕРКА СОСТОЯНИЯ ПЕРЕД РАБОТОЙ
    check_state_or_warn "attach" "$force_flag"
    if [[ $? -ne 0 ]]; then exit 1; fi

    local real_bundle_dir
    real_bundle_dir="$(cd "$BUNDLE_DIR" && pwd -P)"
    local real_attach_path
    real_attach_path="$(cd "$path" && pwd -P)"

    if [ "$real_attach_path" = "$real_bundle_dir" ]; then
        print_error "Нельзя монтировать корневую директорию инфраструктуры ($real_bundle_dir) в качестве workspace."
        print_info "Это нарушает Trust Boundary. Укажите путь к конкретному гостевому проекту."
        exit 1
    fi

    local project_name=$(basename "$path")

    if [ "$port_offset" -eq 0 ]; then
        print_info "Поиск свободного порта..."
        port_offset=$(find_free_offset)
        if [ $? -ne 0 ]; then exit 1; fi
        if [ "$port_offset" -gt 0 ]; then
            print_info "Обнаружено запущенных проектов. Подключаю на offset +$port_offset"
        fi
    fi

    export_dsh_env "$mode" "$port_offset" "$project_name"
    export DSH_WORKSPACE_PATH="$path"
    export DSH_WORKSPACE_NAME="$project_name"

    print_info "Подключение проекта: $project_name"
    print_info "Режим: $mode (порт +$port_offset)"
    print_info "Путь монтирования: $path"

    docker compose -p "$project_name" -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/workspace.yml" up -d
    print_startup_message "$project_name" "$port_offset"
}

cmd_detach() {
    local path="$1"
    if [ -z "$path" ]; then
        print_error "Укажите путь к проекту. Использование: aia detach /полный/путь/к/проекту"
        exit 1
    fi
    local project_name=$(basename "$path")
    print_info "Отключение проекта: $project_name..."
    docker compose -p "$project_name" -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/workspace.yml" down --remove-orphans
    print_success "Проект $project_name отключен"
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
        exit 1
    fi

    print_info "Обновление кредов для проекта: $project..."
    local vars_to_copy=("TODOIST_API_TOKEN" "MCP_TOKEN" "POLZA_API_KEY" "PROXY_KEY")
    local updated=false

    for var in "${vars_to_copy[@]}"; do
        local value
        value=$(grep -E "^${var}=" "$project_env" | cut -d '=' -f2- || true)
        if [ -n "$value" ]; then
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
        print_info "Ни одна из целевых переменных не найдена в .env проекта."
    fi
}

cmd_dsh_help() {
    local help_file="$DOCS_DIR/dsh-help.md"
    if [ -f "$help_file" ]; then
        if command -v less &> /dev/null; then less "$help_file"; else cat "$help_file"; fi
    else
        print_error "Файл справки не найден: $help_file"
    fi
}

cmd_url() {
    local port_offset=""
    local target_container=""
    local show_all=false

    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --port-offset|-o) port_offset="$2"; shift 2 ;;
            --container|-c) target_container="$2"; shift 2 ;;
            --all|-a) show_all=true; shift ;;
            *) print_error "Неизвестный аргумент: $1"; exit 1 ;;
        esac
    done

    # Если не указан конкретный контейнер или offset, ищем все запущенные DSH
    if [ -z "$target_container" ] && [ -z "$port_offset" ]; then
        local dsh_containers
        dsh_containers=$(docker ps --format '{{.Names}}' --filter "name=-dsh$" --filter "status=running" || true)

        if [ -z "$dsh_containers" ]; then
            print_error "Нет запущенных DSH-контейнеров. Выполните 'aia attach'."
            exit 1
        fi

        # Считаем количество контейнеров
        local container_count
        container_count=$(echo "$dsh_containers" | grep -c . || echo 0)

        if [ "$container_count" -gt 1 ] && [ "$show_all" = false ]; then
            echo -e "${BLUE}🔗 Активные DSH-инстансы:${NC}"
            echo "┌──────────────────────┬──────────────────────────────────────────────┬────────┐"
            echo "│ Проект               │ URL                                          │ Offset │"
            echo "├──────────────────────┼──────────────────────────────────────────────┼────────┤"
            
            # Простой конвейер, 100% совместимый с bash 3.2 на macOS
            echo "$dsh_containers" | while IFS= read -r container; do
                [ -z "$container" ] && continue
                local proj_name="${container%-dsh}"
                
                local host_port
                host_port=$(docker inspect --format='{{range $p, $conf := .NetworkSettings.Ports}}{{if eq $p "3080/tcp"}}{{$conf.HostPort}}{{end}}{{end}}' "$container" 2>/dev/null | tr -d '
' || true)
                
                local offset="?"
                local port="3080"
                if [[ "$host_port" =~ ^[0-9]+$ ]]; then
                    offset=$((host_port - 3080))
                    port=$((3080 + offset))
                fi

                local token
                token=$(get_dsh_token "$container" || true)
                local url=""
                if [ "$token" = "no_auth" ] || [ -z "$token" ]; then
                    url="http://127.0.0.1:${port}/"
                elif [ "$token" = "pending" ]; then
                    url="http://127.0.0.1:${port}/ (токен pending)"
                else
                    url="http://127.0.0.1:${port}/?token=${token}"
                fi

                printf "│ %-20s │ %-44s │ %-6s │
" "$proj_name" "$url" "$offset"
            done
            
            echo "└──────────────────────┴──────────────────────────────────────────────┴────────┘"
            echo -e "${YELLOW}💡 Используйте 'aia url --container <имя>' или 'aia url --all' для деталей${NC}"
            return 0
        else
            target_container=$(echo "$dsh_containers" | head -n 1)
        fi
    fi

    # Логика для одного конкретного контейнера или заданного offset
    if [ -n "$port_offset" ]; then
        local port=$((3080 + port_offset))
        if [ -z "$target_container" ]; then
            target_container=$(docker ps --format '{{.Names}}' --filter "name=-dsh$" --filter "status=running" | head -n 1)
        fi
    else
        local port
        port=$(docker inspect --format='{{range $p, $conf := .NetworkSettings.Ports}}{{if eq $p "3080/tcp"}}{{$conf.HostPort}}{{end}}{{end}}' "$target_container" 2>/dev/null | tr -d '
' || true)
        if [ -z "$port" ] || ! [[ "$port" =~ ^[0-9]+$ ]]; then
            port=3080
        fi
    fi

    local token
    token=$(get_dsh_token "$target_container" || true)

    case "$token" in
        "no_container"|"not_running")
            print_error "Контейнер DSH не запущен или не работает."
            exit 1
            ;;
        "no_auth"|""|"pending")
            echo "http://127.0.0.1:${port}/"
            ;;
        *)
            echo "http://127.0.0.1:${port}/?token=${token}"
            ;;
    esac
}

cmd_audit() {
    local lines="${1:-50}"
    local log_file="$BUNDLE_DIR/logs/audit.jsonl"
    if [ ! -f "$log_file" ]; then
        print_error "Файл аудита не найден: $log_file"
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

main() {
    if [ $# -eq 0 ]; then cmd_help; exit 0; fi

    # Глобальный парсинг флага --force
    FORCE_FLAG="no"
    local args=()
    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --force|-f) FORCE_FLAG="yes"; shift ;;
            *) args+=("$1"); shift ;;
        esac
    done
    export FORCE_FLAG

    if [ ${#args[@]} -eq 0 ]; then cmd_help; exit 0; fi

    local command="${args[0]}"
    local command_args=("${args[@]:1}")

    # Безопасная передача аргументов: если массив пустой, не передаём его
    case "$command" in
        start)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_start "${command_args[@]}"; else cmd_start; fi
            ;;
        stop)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_stop "${command_args[@]}"; else cmd_stop; fi
            ;;
        attach)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_attach "${command_args[@]}"; else cmd_attach; fi
            ;;
        detach)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_detach "${command_args[@]}"; else cmd_detach; fi
            ;;
        use-creds)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_use_creds "${command_args[@]}"; else cmd_use_creds; fi
            ;;
        dsh-help)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_dsh_help "${command_args[@]}"; else cmd_dsh_help; fi
            ;;
        url)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_url "${command_args[@]}"; else cmd_url; fi
            ;;
        audit)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_audit "${command_args[@]}"; else cmd_audit; fi
            ;;
        help|--help|-h) cmd_help ;;
        *) print_error "Неизвестная команда: $command"; echo "Используйте 'aia help'"; exit 1 ;;
    esac
}

main "$@"

