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

    # 🛡️ ПРОВЕРКА ЧУВСТВИТЕЛЬНЫХ ФАЙЛОВ И МЕНЮ ВЫБОРА
    local sensitive_found=false
    local found_files_list=""
    
    for pattern in ".env" ".env.*" "*.pem" "*.key" "*.p12" "*.pfx" "id_rsa*" "*.credentials" "*.secret" ".netrc"; do
        local matches
        matches=$(find "$path" -maxdepth 2 -type f -name "$pattern" -not -path "*/.git/*" -not -path "*/node_modules/*" -not -path "*/venv/*" -not -path "*/.venv/*" 2>/dev/null || true)
        if [ -n "$matches" ]; then
            sensitive_found=true
            found_files_list="$found_files_list$matches"$'\n'
        fi
    done

    if [ "$sensitive_found" = true ]; then
        echo ""
        print_warning "Обнаружены чувствительные файлы в проекте:"
        echo "$found_files_list" | grep -v '^$' | while IFS= read -r file; do
            echo "  • $(basename "$file")"
        done
        echo ""
        echo "Доступ к которым может получить агент. Выберите действие:"
        echo ""
        echo "  Подкатегория — перенос секретов:"
        echo "    а) Перенесу вручную (после переноса запустите aia attach --path <path> снова)"
        echo "    б) Перенести автоматически (выполнит aia vault-store)"
        echo ""
        echo "  Основные действия:"
        echo "    1) Перенести секреты в сейф (рекомендуется, эквивалентно 'б')"
        echo "    2) Всё равно подключить проект (не рекомендуется)"
        echo "    3) Отмена"
        echo ""
        
        if [[ "$force_flag" == "yes" ]]; then
            print_info "--force: автоматически выбран вариант 1 (перенос в сейф)"
            choice="1"
        else
            read -p "    Выбор (а/б/1/2/3): " choice
        fi

        case "$choice" in
            а|a)
                print_info "Прерываю attach. Перенесите секреты вручную и повторите команду."
                exit 1
                ;;
            б|b|1)
                local proj_name
                proj_name=$(basename "$path")
                # Вызываем функцию из lib/secrets.sh
                cmd_vault_store "$proj_name" "$path"
                # После успешного vault-store продолжаем attach
                ;;
            2)
                print_warning "Продолжение с риском компрометации секретов..."
                ;;
            3|*)
                print_error "Отменено пользователем."
                exit 1
                ;;
        esac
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
