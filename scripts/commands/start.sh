# ==============================================================================
# commands/start.sh — cmd_start
# ==============================================================================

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
