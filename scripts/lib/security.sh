# ==============================================================================
# lib/security.sh — сканирование на чувствительные файлы (защитный барьер)
# ==============================================================================

scan_sensitive_files() {
    local target_dir="$1"
    local force_flag="${FORCE_FLAG:-no}"
    
    # Паттерны чувствительных файлов
    local sensitive_patterns=(
        ".env"
        ".env.*"
        "*.pem"
        "*.key"
        "*.cer"
        "*.crt"
        "*.p12"
        "*.pfx"
        "*.keystore"
        "*.jks"
        "id_rsa"
        "id_ed25519"
        "id_ecdsa"
        "*.pgp"
        "*.gpg"
        "credentials.json"
        "service-account.json"
    )
    
    local found_files=""
    local count=0
    
    # Поиск чувствительных файлов (без рекурсии в .git, node_modules, venv)
    for pattern in "${sensitive_patterns[@]}"; do
        local matches
        matches=$(find "$target_dir" -maxdepth 2 -type f -name "$pattern" \
                 -not -path "*/.git/*" \
                 -not -path "*/node_modules/*" \
                 -not -path "*/venv/*" \
                 -not -path "*/.venv/*" \
                 2>/dev/null || true)
        
        if [ -n "$matches" ]; then
            found_files="$found_files$matches"$'\n'
            count=$((count + 1))
        fi
    done
    
    if [ "$count" -gt 0 ]; then
        echo ""
        print_warning "КРИТИЧЕСКИЙ РИСК БЕЗОПАСНОСТИ"
        echo "Обнаружены чувствительные файлы в директории проекта:"
        echo "$found_files" | grep -v '^$' | while IFS= read -r file; do
            echo "  - $file"
        done
        echo ""
        echo "Эта директория будет примонтирована в контейнер агента."
        echo "Агент СМОЖЕТ прочитать ваши секреты (нарушение Trust Boundary)."
        echo ""
        echo "Варианты:"
        echo "  [1] Прервать и перенести секреты в безопасное хранилище: \$BUNDLE_DIR/creds/<project>/"
        echo "      (рекомендуется, команда прервётся)"
        echo "  [2] Удалить чувствительные файлы из папки проекта (только если есть бэкап)"
        echo "  [3] Игнорировать риск и продолжить (не рекомендуется)"
        echo ""
        
        if [[ "$force_flag" == "yes" ]]; then
            print_error "--force не может обойти проверку безопасности. Используйте явное подтверждение."
            return 1
        fi
        
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
            1)
                local proj_name
                proj_name=$(basename "$target_dir")
                print_info "Создайте безопасное хранилище: mkdir -p $BUNDLE_DIR/creds/$proj_name"
                print_info "Перенесите файлы туда, удалите их из папки проекта и повторите 'aia attach'"
                return 1
                ;;
            2)
                print_warning "Удаление чувствительных файлов..."
                echo "$found_files" | grep -v '^$' | while IFS= read -r file; do
                    rm -f "$file"
                    print_info "  Удалён: $file"
                done
                print_success "Чувствительные файлы удалены. Продолжаем..."
                return 0
                ;;
            3)
                print_warning "Продолжение с риском компрометации секретов..."
                return 0
                ;;
            *)
                print_error "Неверный выбор. Отменено."
                return 1
                ;;
        esac
    fi
    
    return 0
}
