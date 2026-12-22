# ==============================================================================
# commands/detach.sh — cmd_detach
# ==============================================================================

cmd_detach() {
    local path="$1"
    if [ -z "$path" ]; then
        print_error "Укажите путь к проекту. Использование: aia detach --path /полный/путь/к/проекту"
        exit 1
    fi

    if [ ! -d "$path" ]; then
        print_error "Директория не существует: $path"
        exit 1
    fi

    local project_name
    project_name=$(basename "$path")
    
    # Проверка наличия секретов в сейфе
    local vault_env="$BUNDLE_DIR/creds/${project_name}/.env"
    local has_secrets=false
    if [ -f "$vault_env" ] || [ -d "$BUNDLE_DIR/creds/${project_name}" ]; then
        # Проверяем, есть ли хоть что-то кроме manifest
        if [ "$(ls -A "$BUNDLE_DIR/creds/${project_name}" 2>/dev/null | grep -v '.manifest.json' | wc -l)" -gt 0 ]; then
            has_secrets=true
        fi
    fi

    if [ "$has_secrets" = true ]; then
        echo ""
        print_warning "В сейфе хранятся секреты проекта: $BUNDLE_DIR/creds/${project_name}/"
        echo ""
        echo "Выберите действие:"
        echo "  1) Отсоединить проект без возврата секретов"
        echo "     (секреты останутся в сейфе, могут быть возвращены позже через aia vault-restore)"
        echo "  2) Отсоединить проект и вернуть секреты автоматически"
        echo "     (проект станет самодостаточным, можно перенести на другую машину)"
        echo "  3) Отмена"
        echo ""
        
        local choice
        if [[ "${FORCE_FLAG:-no}" == "yes" ]]; then
            print_info "--force: автоматически выбран вариант 1"
            choice="1"
        else
            read -p "    Выбор (1/2/3): " choice
        fi

        case "$choice" in
            2)
                print_info "Выполняю возврат секретов перед отключением..."
                cmd_vault_restore "$project_name" "$path" || {
                    print_error "Не удалось вернуть секреты. Отмена detach."
                    exit 1
                }
                ;;
            3|*)
                print_info "Отменено пользователем."
                exit 0
                ;;
        esac
    fi

    print_info "Отключение проекта: $project_name..."
    docker compose -p "$project_name" -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/workspace.yml" down --remove-orphans
    
    if [ "$has_secrets" = true ] && [ "$choice" != "2" ]; then
        echo ""
        print_info "ℹ️  Секреты остались в сейфе: $BUNDLE_DIR/creds/${project_name}/"
        print_info "Для возврата в проект: aia vault-restore $project_name $path"
    fi
    
    print_success "Проект $project_name отключен"
}