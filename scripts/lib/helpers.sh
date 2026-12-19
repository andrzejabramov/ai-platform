# ==============================================================================
# lib/helpers.sh — токены DSH, поиск offset, env-экспорт, startup-сообщение
# ==============================================================================

get_dsh_token() {
    local target_container="${1:-}"
    if [ -z "$target_container" ]; then
        target_container=$(docker ps --format '{{.Names}}' --filter "name=-dsh$" | head -n 1)
    fi

    if [ -z "$target_container" ]; then
        echo "no_container"
        return 1
    fi

    local status
    status=$(docker inspect --format='{{.State.Status}}' "$target_container" 2>/dev/null || echo "unknown")
    if [ "$status" != "running" ]; then
        echo "not_running"
        return 1
    fi

    local token
    token=$(docker logs "$target_container" 2>&1 | grep -oE 'token=[^&[:space:]]+' | head -n 1 | sed 's/token=//' || true)
    
    if [ -n "$token" ]; then
        echo "$token"
        return 0
    fi
    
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
