# ==============================================================================
# commands/audit.sh — cmd_audit
# ==============================================================================

cmd_audit() {
    local lines="${1:-50}"
    local log_file="$BUNDLE_DIR/logs/audit.jsonl"
    if [ ! -f "$log_file" ]; then
        print_error "Файл аудита не найден: $log_file"
        exit 1
    fi
    echo -e "${BLUE}Последние $lines событий аудита:${NC}"
    echo ""
    tail -n "$lines" "$log_file" | while IFS= read -r line; do
        if command -v jq &> /dev/null; then
            echo "$line" | jq -c '{timestamp: .timestamp, service: .service, action: .action, status: .status}' 2>/dev/null || echo "$line"
        else
            echo "$line"
        fi
    done
}
