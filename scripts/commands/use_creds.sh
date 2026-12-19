# ==============================================================================
# commands/use_creds.sh — cmd_use_creds (безопасное хранилище)
# ==============================================================================

cmd_use_creds() {
    if [ $# -lt 1 ]; then
        print_error "Укажите имя проекта. Использование: aia use-creds <project>"
        exit 1
    fi
    local project="$1"
    
    # 🛡️ НОВОЕ: Читаем из безопасного хранилища оркестратора, а не из папки проекта
    local project_env="$BUNDLE_DIR/creds/${project}/.env"
    local bundle_env="$BUNDLE_DIR/.env"

    if [ ! -f "$project_env" ]; then
        print_error "Безопасное хранилище кредов для проекта '$project' не найдено."
        print_info "Создайте файл: mkdir -p $BUNDLE_DIR/creds/$project && touch $BUNDLE_DIR/creds/$project/.env"
        print_info "И перенесите туда секреты из папки проекта."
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
        print_info "Ни одна из целевых переменных не найдена в $project_env."
    fi
}
