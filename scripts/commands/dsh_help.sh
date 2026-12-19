# ==============================================================================
# commands/dsh_help.sh — cmd_dsh_help
# ==============================================================================

cmd_dsh_help() {
    local help_file="$DOCS_DIR/dsh-help.md"
    if [ -f "$help_file" ]; then
        if command -v less &> /dev/null; then less "$help_file"; else cat "$help_file"; fi
    else
        print_error "Файл справки не найден: $help_file"
    fi
}
