# ==============================================================================
# lib/state.sh — обнаружение стеков, классификация, остановка, проверки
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
    
    docker compose -p "$project_name" -f "$BUNDLE_DIR/docker-compose.yml" down --remove-orphans 2>&1 || true
    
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
        local type
        type=$(classify_stack "$stack")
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
