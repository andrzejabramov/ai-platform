# ==============================================================================
# commands/url.sh — cmd_url
# ==============================================================================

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
                host_port=$(docker inspect --format='{{range $p, $conf := .NetworkSettings.Ports}}{{if eq $p "3080/tcp"}}{{$conf.HostPort}}{{end}}{{end}}' "$container" 2>/dev/null | tr -d '\n' || true)
                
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

                printf "│ %-20s │ %-44s │ %-6s │\n" "$proj_name" "$url" "$offset"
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
        port=$(docker inspect --format='{{range $p, $conf := .NetworkSettings.Ports}}{{if eq $p "3080/tcp"}}{{$conf.HostPort}}{{end}}{{end}}' "$target_container" 2>/dev/null | tr -d '\n' || true)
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
