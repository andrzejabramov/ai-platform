# ==============================================================================
# lib/secrets.sh — Модуль работы с секретами (Single Source of Truth)
# ==============================================================================

# Проверка зависимости
if ! command -v jq &> /dev/null; then
    print_error "Для работы с секретами необходим 'jq'. Установите его: brew install jq"
    exit 1
fi

VAULT_DIR="$BUNDLE_DIR/creds"
SENSITIVE_PATTERNS=(".env" ".env.*" "*.pem" "*.key" "*.p12" "*.pfx" "id_rsa*" "*.credentials" "*.secret" ".netrc")
PLACEHOLDERS=("REPLACE_WITH_VAULT_VALUE" "your_key_here" "changeme" "TODO" "")
SENSITIVE_VAR_NAMES=("POLZA_API_KEY" "TODOIST_API_TOKEN" "MCP_TOKEN")

# --- Утилиты ---

is_placeholder() {
    local value="$1"
    for placeholder in "${PLACEHOLDERS[@]}"; do
        if [ "$value" = "$placeholder" ]; then
            return 0
        fi
    done
    return 1
}

check_agent_inactive() {
    local project="$1"
    if docker ps --filter "name=${project}-dsh" --format "{{.Names}}" 2>/dev/null | grep -q .; then
        print_error "⛔ Агент DSH для проекта '$project' активен."
        print_info "Сначала остановите стек: aia detach --path <path>"
        print_info "Или выполните: aia stop"
        return 1
    fi
    return 0
}

ensure_vault_dir() {
    local project="$1"
    if [ ! -d "$VAULT_DIR/$project" ]; then
        mkdir -p "$VAULT_DIR/$project"
    fi
}

# --- Работа с Manifest ---

update_manifest() {
    local project="$1"
    local filename="$2"
    local original_path="$3"
    local type="$4"
    local action="$5"
    local manifest_file="$VAULT_DIR/$project/.manifest.json"

    if [ ! -f "$manifest_file" ]; then
        echo "{\"timestamp\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\", \"project_path\": \"$original_path\", \"files\": {}}" > "$manifest_file"
    fi

    local tmp_file
    tmp_file=$(mktemp)
    jq --arg key "$filename" \
       --arg path "$original_path" \
       --arg type "$type" \
       --arg action "$action" \
       '.files[$key] = {"original_path": $path, "type": $type, "action": $action}' \
       "$manifest_file" > "$tmp_file" && mv "$tmp_file" "$manifest_file"
}

# --- Основные операции миграции ---

migrate_secrets_to_vault() {
    local project="$1"
    local project_path="$2"
    local timestamp
    timestamp=$(date +%Y%m%d_%H%M%S)
    
    ensure_vault_dir "$project"
    
    local found_files=()
    for pattern in "${SENSITIVE_PATTERNS[@]}"; do
        while IFS= read -r -d '' file; do
            found_files+=("$file")
        done < <(find "$project_path" -maxdepth 2 -type f -name "$pattern" -not -path "*/.git/*" -not -path "*/node_modules/*" -not -path "*/venv/*" -not -path "*/.venv/*" -print0 2>/dev/null)
    done

    if [ ${#found_files[@]} -eq 0 ]; then
        print_info "Чувствительные файлы не найдены. Миграция не требуется."
        return 0
    fi

    print_info "Начинаю перенос ${#found_files[@]} файлов в сейф..."

    for file in "${found_files[@]}"; do
        local filename
        filename=$(basename "$file")
        local abs_path
        abs_path="$(cd "$(dirname "$file")" && pwd)/$filename"

        if [[ "$filename" == .env* ]]; then
            # 1. Бэкап
            cp "$file" "$VAULT_DIR/$project/${filename}.original.${timestamp}"
            
            # 2. Мёрж (если vault .env уже существует)
            if [ -f "$VAULT_DIR/$project/.env" ]; then
                cp "$VAULT_DIR/$project/.env" "$VAULT_DIR/$project/.env.before-merge.${timestamp}"
                for var in "${SENSITIVE_VAR_NAMES[@]}"; do
                    local vault_val proj_val
                    proj_val=$(grep -E "^${var}=" "$file" | cut -d '=' -f2- || true)
                    vault_val=$(grep -E "^${var}=" "$VAULT_DIR/$project/.env" | cut -d '=' -f2- || true)
                    
                    if [ -n "$proj_val" ] && ! is_placeholder "$proj_val"; then
                        if [ -z "$vault_val" ] || is_placeholder "$vault_val"; then
                            # Заменяем заглушку или добавляем новый ключ
                            sed -i.bak "/^${var}=/d" "$VAULT_DIR/$project/.env"
                            echo "${var}=${proj_val}" >> "$VAULT_DIR/$project/.env"
                            rm -f "$VAULT_DIR/$project/.env.bak"
                        fi
                    fi
                done
            else
                cp "$file" "$VAULT_DIR/$project/.env"
            fi

            # 3. Санитизация оригинала
            for var in "${SENSITIVE_VAR_NAMES[@]}"; do
                if grep -qE "^${var}=" "$file"; then
                    sed -i.bak "s|^${var}=.*|${var}=REPLACE_WITH_VAULT_VALUE|" "$file"
                    rm -f "${file}.bak"
                fi
            done

            # 4. Переименование
            mv "$file" "${file}.removed"
            update_manifest "$project" "$filename" "$abs_path" "env" "sanitize_and_rename"
            
        else
            # Бинарные файлы: перемещение
            local dest="$VAULT_DIR/$project/$filename"
            if [ -f "$dest" ]; then
                dest="$VAULT_DIR/$project/${filename}.${timestamp}"
            fi
            mv "$file" "$dest"
            update_manifest "$project" "$filename" "$abs_path" "binary" "move"
        fi
    done

    print_success "Секреты успешно перенесены в сейф: $VAULT_DIR/$project/"
}

migrate_secrets_from_vault() {
    local project="$1"
    local project_path="$2"
    local manifest_file="$VAULT_DIR/$project/.manifest.json"

    if [ ! -f "$manifest_file" ]; then
        print_error "⛔ Manifest не найден: $manifest_file"
        print_info "Невозможно восстановить пути бинарных файлов автоматически."
        print_info "Вы можете вернуть их вручную из $VAULT_DIR/$project/"
        return 1
    fi

    print_info "Чтение manifest и восстановление файлов..."

    # Читаем manifest построчно через jq
    jq -r '.files | to_entries[] | "\(.key)|\(.value.original_path)|\(.value.type)|\(.value.action)"' "$manifest_file" | while IFS='|' read -r filename original_path type action; do
        
        if [ "$action" = "move" ]; then
            local vault_file="$VAULT_DIR/$project/$filename"
            # Если файл был переименован с timestamp, найдём его
            if [ ! -f "$vault_file" ]; then
                vault_file=$(ls -1 "$VAULT_DIR/$project/${filename}".* 2>/dev/null | head -n 1)
            fi

            if [ -n "$vault_file" ] && [ -f "$vault_file" ]; then
                mkdir -p "$(dirname "$original_path")"
                cp "$vault_file" "$original_path"
                if [[ "$filename" == id_rsa* ]]; then
                    chmod 600 "$original_path"
                fi
                print_info "Восстановлено: $filename → $original_path"
            else
                print_warning "Файл не найден в сейфе: $filename"
            fi

        elif [ "$action" = "sanitize_and_rename" ]; then
            local removed_file="$project_path/.env.removed"
            if [ -f "$removed_file" ]; then
                cp "$VAULT_DIR/$project/.env" "$project_path/.env"
                rm "$removed_file"
                print_info "Восстановлено: .env (реальные значения)"
            fi
        fi
    done

    # Опционально: удаляем manifest после успешного восстановления
    # rm "$manifest_file"
    
    print_success "Секреты возвращены в проект."
}

# --- Интерактивные подтверждения (3 этапа) ---

print_warning_stages() {
    local operation="$1"
    local project="$2"
    
    echo ""
    if [ "$operation" = "store" ]; then
        print_warning "КОМАНДА: aia vault-store $project"
        echo "Эта операция выполнит:"
        echo "  1. Найдёт все чувствительные файлы (.env, *.pem, *.key, id_rsa)"
        echo "  2. Создаст бэкапы в $VAULT_DIR/$project/"
        echo "  3. Заменит реальные значения в .env на заглушки"
        echo "  4. Переместит бинарные файлы в сейф"
        echo "  5. Переименует .env в .env.removed"
        echo ""
        echo "⚠️  После выполнения:"
        echo "  - В проекте НЕ останется ни одного чувствительного файла"
        echo "  - Все секреты будут храниться только в оркестраторе"
        echo "  - Агент DSH не сможет получить доступ к реальным ключам"
    else
        print_warning "КОМАНДА: aia vault-restore $project"
        echo "Эта операция выполнит:"
        echo "  1. Восстановит .env из сейфа в проект"
        echo "  2. Вернёт бинарные файлы из сейфа в проект"
        echo "  3. Удалит файлы .env.removed"
        echo ""
        echo "⚠️  После выполнения:"
        echo "  - В проекте СНОВА появятся реальные секреты"
        echo "  - Агент DSH потенциально сможет их прочитать"
        echo "  - Проект станет самодостатемым (можно перенести)"
    fi
    echo ""
}

confirm_operation() {
    local operation="$1"
    local project="$2"
    
    local action_text="перенести секреты в безопасное хранилище"
    [ "$operation" = "restore" ] && action_text="вернуть секреты в проект"

    echo "Вы уверены, что хотите $action_text?"
    echo ""
    if [ "$operation" = "store" ]; then
        echo "  ✅ Защитит секреты от утечки через агента"
        echo "  ✅ Создаст бэкапы всех чувствительных файлов"
        echo "  ⚠️  Удалит чувствительные файлы из проекта (останутся в сейфе)"
    else
        echo "  ✅ Сделает проект самодостаточным (можно перенести)"
        echo "  ⚠️  Вернёт реальные секреты в папку проекта"
        echo "  ⚠️  Агент DSH потенциально сможет получить к ним доступ"
    fi
    echo ""
    
    local choice
    read -p "[1] Да, $action_text (рекомендуется)
[2] Нет, отменить операцию
> " choice
    
    if [ "$choice" != "1" ]; then
        print_info "Операция отменена."
        return 1
    fi
    return 0
}

final_confirmation() {
    local operation="$1"
    local project="$2"
    
    echo ""
    print_warning "ФИНАЛЬНОЕ ПОДТВЕРЖДЕНИЕ"
    echo ""
    if [ "$operation" = "store" ]; then
        echo "Вы собираетесь перенести секреты проекта '$project' в сейф."
        echo "После выполнения:"
        echo "  - Файл .env будет переименован в .env.removed"
        echo "  - Бинарные файлы будут перемещены в creds/$project/"
        echo "  - В проекте останутся только заглушки"
        echo ""
        echo "Это действие НЕОБРАТИМО без явного вызова aia vault-restore."
    else
        echo "Вы собираетесь вернуть секреты проекта '$project' из сейфа в проект."
        echo "После выполнения:"
        echo "  - Файл .env.removed будет переименован обратно в .env"
        echo "  - Бинарные файлы из creds/$project/ будут скопированы в проект"
        echo "  - В проекте появятся реальные секреты"
        echo ""
        echo "Убедитесь, что вы понимаете риски."
    fi
    echo ""
    
    local input_project
    read -p "Введите название проекта для подтверждения: $project
> " input_project
    
    if [ "$input_project" != "$project" ]; then
        print_error "Название проекта не совпадает. Операция отменена."
        return 1
    fi
    return 0
}

# --- Публичные команды CLI ---

cmd_vault_store() {
    local project="$1"
    local path="$2"
    
    if [ -z "$project" ] || [ -z "$path" ]; then
        print_error "Использование: aia vault-store <project> <path>"
        exit 1
    fi
    
    check_agent_inactive "$project" || exit 1
    
    print_warning_stages "store" "$project"
    confirm_operation "store" "$project" || exit 0
    final_confirmation "store" "$project" || exit 0
    
    print_info "Выполняется перенос секретов в сейф..."
    migrate_secrets_to_vault "$project" "$path"
}

cmd_vault_restore() {
    local project="$1"
    local path="$2"
    
    if [ -z "$project" ] || [ -z "$path" ]; then
        print_error "Использование: aia vault-restore <project> <path>"
        exit 1
    fi
    
    check_agent_inactive "$project" || exit 1
    
    print_warning_stages "restore" "$project"
    confirm_operation "restore" "$project" || exit 0
    final_confirmation "restore" "$project" || exit 0
    
    print_info "Выполняется возврат секретов из сейфа..."
    migrate_secrets_from_vault "$project" "$path"
}