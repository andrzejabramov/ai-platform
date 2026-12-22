#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# AIA CLI (AI Agent Infrastructure)
# Управление инфраструктурной оболочкой для AI-агентов
#
# Главный файл — точка входа. Вся логика разбита на модули:
#   lib/common.sh    — цвета, утилиты вывода, глобальные переменные, help
#   lib/state.sh     — управление состоянием стеков
#   lib/helpers.sh   — токены DSH, offset, env-экспорт
#   lib/security.sh  — сканирование на чувствительные файлы (защитный барьер)
#   commands/*.sh    — реализации команд (start, stop, attach, ...)
# ==============================================================================

# Определение пути к скрипту (с поддержкой симлинка)
if [ -L "${BASH_SOURCE[0]}" ]; then
    SCRIPT_PATH="$(readlink "${BASH_SOURCE[0]}")"
else
    SCRIPT_PATH="${BASH_SOURCE[0]}"
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
export SCRIPT_DIR

# Подключение библиотек (порядок важен: зависимости сначала)
source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/state.sh"
source "$SCRIPT_DIR/lib/helpers.sh"
source "$SCRIPT_DIR/lib/security.sh"
source "$SCRIPT_DIR/lib/secrets.sh"

# Подключение команд
source "$SCRIPT_DIR/commands/start.sh"
source "$SCRIPT_DIR/commands/stop.sh"
source "$SCRIPT_DIR/commands/attach.sh"
source "$SCRIPT_DIR/commands/detach.sh"
source "$SCRIPT_DIR/commands/use_creds.sh"
source "$SCRIPT_DIR/commands/vault_store.sh"  
source "$SCRIPT_DIR/commands/vault_restore.sh"
source "$SCRIPT_DIR/commands/dsh_help.sh"
source "$SCRIPT_DIR/commands/url.sh"
source "$SCRIPT_DIR/commands/audit.sh"

# ==============================================================================
# Точка входа
# ==============================================================================
main() {
    if [ $# -eq 0 ]; then cmd_help; exit 0; fi

    # Глобальный парсинг флага --force
    FORCE_FLAG="no"
    local args=()
    while [[ "$#" -gt 0 ]]; do
        case $1 in
            --force|-f) FORCE_FLAG="yes"; shift ;;
            *) args+=("$1"); shift ;;
        esac
    done
    export FORCE_FLAG

    if [ ${#args[@]} -eq 0 ]; then cmd_help; exit 0; fi

    local command="${args[0]}"
    local command_args=("${args[@]:1}")

    # Безопасная передача аргументов (bash 3.2 совместимость)
    case "$command" in
        start)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_start "${command_args[@]}"; else cmd_start; fi
            ;;
        stop)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_stop "${command_args[@]}"; else cmd_stop; fi
            ;;
        attach)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_attach "${command_args[@]}"; else cmd_attach; fi
            ;;
        detach)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_detach "${command_args[@]}"; else cmd_detach; fi
            ;;
        use-creds)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_use_creds "${command_args[@]}"; else cmd_use_creds; fi
            ;;
        dsh-help)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_dsh_help "${command_args[@]}"; else cmd_dsh_help; fi
            ;;
        url)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_url "${command_args[@]}"; else cmd_url; fi
            ;;
        vault-store)
            if [ ${#command_args[@]} -ge 2 ]; then cmd_vault_store "${command_args[@]}"; else cmd_vault_store; fi
            ;;
        vault-restore)
            if [ ${#command_args[@]} -ge 2 ]; then cmd_vault_restore "${command_args[@]}"; else cmd_vault_restore; fi
            ;;
        audit)
            if [ ${#command_args[@]} -gt 0 ]; then cmd_audit "${command_args[@]}"; else cmd_audit; fi
            ;;
        help|--help|-h) cmd_help ;;
        *) print_error "Неизвестная команда: $command"; echo "Используйте 'aia help'"; exit 1 ;;
    esac
}

main "$@"
