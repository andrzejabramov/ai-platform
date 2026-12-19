# ==============================================================================
# commands/detach.sh — cmd_detach
# ==============================================================================

cmd_detach() {
    local path="$1"
    if [ -z "$path" ]; then
        print_error "Укажите путь к проекту. Использование: aia detach /полный/путь/к/проекту"
        exit 1
    fi
    local project_name
    project_name=$(basename "$path")
    print_info "Отключение проекта: $project_name..."
    docker compose -p "$project_name" -f "$COMPOSE_FILE" -f "$OVERRIDES_DIR/workspace.yml" down --remove-orphans
    print_success "Проект $project_name отключен"
}
