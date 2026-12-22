# ==============================================================================
# commands/vault_restore.sh — обёртка для cmd_vault_restore
# ==============================================================================

if ! declare -f cmd_vault_restore > /dev/null; then
    print_error "Модуль secrets.sh не загружен"
    exit 1
fi