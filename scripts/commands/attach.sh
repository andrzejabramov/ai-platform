# ==============================================================================
# commands/attach.sh — cmd_attach
# ==============================================================================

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

    # 🛡️ НОВОЕ: Защитный барьер безопасности (сканирование на чувствительные файлы)
    scan_sensitive_files "$path"
    if [[ $? -ne 0 ]]; then exit 1; fi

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

    local project_name
    project_name=$(basename "$path")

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
