# ==============================================================================
# commands/stop.sh — cmd_stop (100% совместимость с bash 3.2 и set -u)
# ==============================================================================

cmd_stop() {
    local force_flag="${FORCE_FLAG:-no}"
    local stacks_str
    stacks_str=$(detect_running_stacks)

    if [ -z "$stacks_str" ]; then
        print_info "Нет запущенных стеков AIA."
        return 0
    fi

    # Используем строки и счётчики вместо массивов для избежания unbound variable в bash 3.2
    local base_stacks=""
    local project_stacks=""
    local base_count=0
    local project_count=0

    for stack in $stacks_str; do
        local type
        type=$(classify_stack "$stack")
        if [[ "$type" == "base" ]]; then
            if [ -z "$base_stacks" ]; then
                base_stacks="$stack"
            else
                base_stacks="$base_stacks $stack"
            fi
            base_count=$((base_count + 1))
        else
            if [ -z "$project_stacks" ]; then
                project_stacks="$stack"
            else
                project_stacks="$project_stacks $stack"
            fi
            project_count=$((project_count + 1))
        fi
    done

    # Режим --force: просто останавливаем всё без вопросов
    if [[ "$force_flag" == "yes" ]]; then
        print_info "--force: останавливаем все запущенные стеки"
        for stack in $base_stacks; do
            [ -n "$stack" ] && stop_stack "$stack"
        done
        for stack in $project_stacks; do
            [ -n "$stack" ] && stop_stack "$stack"
        done
        print_success "Инфраструктура остановлена"
        return 0
    fi

    # Сценарий 1: Запущены и базовый, и проектные стеки
    if [[ $base_count -gt 0 ]] && [[ $project_count -gt 0 ]]; then
        print_warning "Обнаружены работающие проектные и базовый стеки"
        echo "    Варианты:"
        echo "    [1] Остановить все стеки (базовый и проектные)"
        echo "    [2] Остановить только базовый стек"
        echo "    [3] Отменить"
        echo ""
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
            1)
                for stack in $base_stacks; do [ -n "$stack" ] && stop_stack "$stack"; done
                for stack in $project_stacks; do [ -n "$stack" ] && stop_stack "$stack"; done
                ;;
            2)
                for stack in $base_stacks; do [ -n "$stack" ] && stop_stack "$stack"; done
                ;;
            *)
                print_error "Отменено"
                return 0
                ;;
        esac

    # Сценарий 2: Запущены только проектные стеки (один или несколько)
    elif [[ $project_count -gt 0 ]]; then
        print_warning "Обнаружены работающие проектные стеки:"
        for stack in $project_stacks; do [ -n "$stack" ] && echo "    - $stack"; done
        echo ""
        echo "    Варианты:"
        echo "    [1] Остановить все проектные стеки"
        echo "    [2] Остановить конкретный проектный стек"
        echo "    [3] Отменить"
        echo ""
        read -p "    Выбор (1/2/3): " choice
        case "$choice" in
            1)
                for stack in $project_stacks; do [ -n "$stack" ] && stop_stack "$stack"; done
                ;;
            2)
                echo "    Доступные проектные стеки:"
                local i=1
                for stack in $project_stacks; do
                    [ -n "$stack" ] && echo "    [$i] $stack" && i=$((i + 1))
                done
                echo ""
                read -p "    Введите номер стека для остановки: " proj_choice
                if [[ "$proj_choice" =~ ^[0-9]+$ ]] && [[ $proj_choice -ge 1 ]] && [[ $proj_choice -le $project_count ]]; then
                    local target_stack
                    # ИСПРАВЛЕНИЕ: добавлен grep -v '^$' для фильтрации пустых строк
                    target_stack=$(echo "$project_stacks" | tr ' ' '\n' | grep -v '^$' | sed -n "${proj_choice}p")
                    if [ -n "$target_stack" ]; then
                        stop_stack "$target_stack"
                    else
                        print_error "Не удалось определить стек. Отменено."
                        return 0
                    fi
                else
                    print_error "Неверный выбор. Отменено."
                    return 0
                fi
                ;;
            *)
                print_error "Отменено"
                return 0
                ;;
        esac

    # Сценарий 3: Запущен только базовый стек
    elif [[ $base_count -gt 0 ]]; then
        local first_base
        first_base=$(echo "$base_stacks" | tr ' ' '\n' | grep -v '^$' | head -n 1)
        print_warning "Обнаружен работающий базовый стек: $first_base"
        echo ""
        read -p "    Остановить его? (y/N): " choice
        if [[ "$choice" == "y" || "$choice" == "Y" ]]; then
            for stack in $base_stacks; do [ -n "$stack" ] && stop_stack "$stack"; done
        else
            print_error "Отменено"
            return 0
        fi
    fi

    print_success "Инфраструктура остановлена"
}
