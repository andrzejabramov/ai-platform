# ==============================================================================
# commands/use_creds.sh — cmd_use_creds (только hot-reload)
# ==============================================================================

cmd_use_creds() {
    if [ $# -lt 1 ]; then
        print_error "Укажите имя проекта. Использование: aia use-creds <project>"
        exit 1
    fi
    local project="$1"
    
    local project_env="$BUNDLE_DIR/creds/${project}/.env"

    if [ ! -f "$project_env" ]; then
        print_error "Безопасное хранилище кредов для проекта '$project' не найдено."
        print_info "Создайте файл: mkdir -p $BUNDLE_DIR/creds/$project && touch $BUNDLE_DIR/creds/$project/.env"
        print_info "И заполните его реальными ключами (POLZA_API_KEY=...)"
        exit 1
    fi

    print_info "Перезапуск secrets-proxy для применения текущих кредов из сейфа..."
    docker compose -f "$COMPOSE_FILE" restart secrets-proxy
    print_success "secrets-proxy перезапущен. Новые креды применены."
}