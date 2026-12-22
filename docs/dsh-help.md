## 📄 Файл 7: `docs/dsh-help.md` (обновлённый)

````markdown
# DeepSeek Harness (DSH) — порядок настройки

Справка вызывается командой: `aia dsh-help`

## 0. Что такое DSH и где он живёт

DSH (контейнер `<project>-dsh`) — веб-интерфейс AI-агента. Он работает в песочнице и видит **ТОЛЬКО** примонтированный workspace проекта-гостя.

**Агент НЕ должен видеть:**

- `.env` файлы (ни бандла, ни проекта)
- Реальные API-токены провайдеров и сервисов
- `docker.sock` хоста
- Директорию `scripts/` и конфиги инфраструктуры

Всё это — **Trust Boundary**. Если агент просит показать содержимое `.env` или подключить провайдера «настоящим ключом» — это нарушение границы.

**Запрет на монтирование корня инфраструктуры:**
Команда `aia attach --path /путь/к/ai-platform` будет заблокирована с ошибкой, так как это нарушает Trust Boundary (циклическое монтирование).

## 1. Запустить инфраструктуру и подключить проект

### Вариант A: Только проект (рекомендуется для повседневной работы)

```bash
aia attach --path /Users/andrejabramov/Desktop/projects/<project_name>
```
````

Эта команда:

- Автоматически найдёт свободный offset (проверяет все 4 порта: 3080, 8001, 8002, 8090)
- Поднимет изолированный стек `<project_name>-*` с собственными портами
- Примонтирует workspace проекта
- 🆕 **Сканирует на чувствительные файлы** и предложит перенести их в сейф

В выводе будет строка:

```
🔗 DeepSeek Harness: http://127.0.0.1:3080/?token=<...>
```

или (если аутентификация отключена):

```
🔗 DeepSeek Harness: http://127.0.0.1:3080/
```

### Вариант B: Базовый стек + проект (редко, для отладки)

```bash
aia start                    # только базовая инфраструктура ai-platform-*
aia attach --path /Users/andrejabramov/Desktop/projects/<project_name>
```

**Важно:** Если базовый стек уже запущен, `aia attach` выведет предупреждение и предложит варианты:

1. Остановить базовый стек и продолжить (рекомендуется)
2. Запустить проект на следующем свободном offset
3. Отменить

Используйте флаг `--force` для автоматического выбора варианта 1:

```bash
aia attach --path /Users/.../skill_processor --force
```

## 2. Проверить workspace

Перед настройкой провайдера убедись, что проект виден агенту:

```bash
docker exec <project_name>-dsh ls -la /workspace/
```

Ожидаемо: директория с именем подключённого проекта, например `skill_processor`.

В UI DSH в настройках workspace укажи путь **ВНУТРИ контейнера**:

```
/workspace/<project_name>
```

**НЕ указывай** хостовый путь `/Users/.../projects/<project_name>` — его в контейнере нет.

**Важно:** Один агент — один активный проект. Переключение:

```bash
aia detach --path /Users/.../old_project
aia attach --path /Users/.../new_project
```

## 3. Подключить провайдера LLM

### 3.1 Правильный способ — через `secrets-proxy` (рекомендуется)

**Смысл оболочки:** реальный ключ провайдера хранится в сейфе `ai-platform/creds/<project>/.env`, а DSH получает только публичный `PROXY_KEY` и адрес прокси.

В настройках провайдера DSH выбери тип "OpenAI-compatible" и заполни:

- **Base URL:** `http://secrets-proxy:8080/v1`
- **API Key:** `<значение PROXY_KEY из корневого .env бандла>`
- **Model:** `<имя модели, разрешённой в whitelist secrets-proxy>`

**Почему Base URL — имя сервиса, а не 127.0.0.1:**
Контейнеры общаются внутри сети `aia-internal` по DNS-именам сервисов. `127.0.0.1` внутри DSH — это сам DSH, а не прокси.

**Реальный ключ провайдера** (`POLZA_API_KEY` и др.) подставляет `secrets-proxy` на лету при проксировании запроса. Агент его никогда не видит.

Перед этим убедись, что креды проекта загружены в сейф:

```bash
aia vault-store <project_name> /путь/к/проекту
```

Или, если секреты уже в сейфе, выполни hot-reload:

```bash
aia use-creds <project_name>
```

### 3.2 Прямой способ — ТОЛЬКО для разовой отладки

Если маршрут в `secrets-proxy` ещё не настроен, можно временно подключить провайдера напрямую. Помни о последствиях:

- Реальный ключ сохранится в volume `dsh-data`
- Агент потенциально сможет его прочитать через настройки/историю
- После отладки ключ нужно ротировать у провайдера

Для Polza (агрегатор LLM) уточни в личном кабинете:

- Актуальный Base URL API (OpenAI-совместимый endpoint)
- Точное имя модели из списка доступных
- Остаток квоты

**Не угадывай значения** — скопируй их из кабинета провайдера.

## 4. Проверить, что провайдер работает

Из контейнера DSH (быстрая проверка связности с прокси):

```bash
docker exec <project_name>-dsh python -c "import urllib.request; print(urllib.request.urlopen('http://secrets-proxy:8080/health', timeout=5).status)"
```

Ожидаемо: `200`

Проверка самого LLM-вызова — отправь в чате DSH простой запрос («привет»). Если ответа нет, смотри раздел Troubleshooting.

## 5. Troubleshooting

| Симптом                                               | Причина                                       | Что делать                                                                      |
| ----------------------------------------------------- | --------------------------------------------- | ------------------------------------------------------------------------------- |
| Ссылка открывается, но UI просит токен                | Токен не подставился в URL                    | `aia url`, скопировать ссылку целиком                                           |
| `token=pending` в выводе                              | DSH ещё не инициализировался                  | Подождать, повторить `aia url`                                                  |
| URL содержит `?token=no_auth`                         | Устаревшая версия CLI                         | Обновить CLI                                                                    |
| В UI пустой workspace                                 | Проект не примонтирован                       | `aia attach --path <path>`, проверить `docker exec <project>-dsh ls /workspace` |
| `401 / invalid api key`                               | Неверный `PROXY_KEY` или креды не загружены   | `aia use-creds <project>`, перезапустить `secrets-proxy`                        |
| `403 / route not allowed`                             | Маршрут не в whitelist `secrets-proxy`        | Добавить маршрут в конфиг `secrets-proxy`                                       |
| `Connection refused` к `secrets-proxy`                | Прокси не поднят или не в сети `aia-internal` | Проверить `docker ps`                                                           |
| `429 / quota exceeded`                                | Исчерпана квота провайдера                    | Проверить баланс в кабинете провайдера                                          |
| Агент пишет «задача создана», но её нет               | Галлюцинация успеха                           | Проверить аудит: `aia audit`, сверить реальные вызовы                           |
| Настройки провайдера сбросились                       | Volume `dsh-data` удалён (`down -v`)          | Настроить заново; **НЕ использовать** `down -v` без нужды                       |
| `aia attach` предупреждает о базовом стеке            | Запущен `ai-platform-*`                       | Выбрать вариант 1 (остановить) или использовать `--force`                       |
| 🆕 `aia attach` предупреждает о чувствительных файлах | В проекте есть `.env`, `*.pem`, `*.key`       | Выполнить `aia vault-store <project> <path>`                                    |
| 🆕 `aia vault-store` отказывает                       | Агент DSH активен                             | Сначала выполните `aia detach`                                                  |

## 6. Где смотреть, что агент делал на самом деле

Все обращения к инструментам проходят через `infra-proxy` и пишутся в аудит:

```bash
aia audit          # последние события
```

Если агент утверждает, что выполнил действие, а в аудите нет соответствующего события — действие не выполнялось. Это основной способ проверки.

## 7. Полезные команды

```bash
aia help                  # все команды CLI
aia url                   # ссылка на DSH с токеном (или таблица всех URL)
aia url --all             # таблица всех активных DSH-инстансов
aia attach --path <path>  # подключить проект
aia detach --path <path>  # отключить проект
aia vault-store <project> <path>   # 🆕 перенести секреты в сейф
aia vault-restore <project> <path> # 🆕 вернуть секреты из сейфа
aia use-creds <project>   # hot-reload секретов в secrets-proxy
aia stop                  # остановить все стеки (спросит о проектных)
aia stop --force          # остановить все стеки без вопросов
aia dsh-help              # показать эту справку
aia audit [N]             # последние N событий аудита
```

**Глобальный флаг `--force`:**
Автоматически выбирать рекомендуемое действие в интерактивных prompts. Поведение зависит от команды:

- `aia attach --force`: автоматически останавливает базовый стек, если он запущен; автоматически выбирает вариант "1" (перенос секретов) при обнаружении чувствительных файлов
- `aia stop --force`: автоматически останавливает все стеки без вопросов
- `aia start --force`: автоматически подтверждает запуск, если есть проектные стеки
- `aia detach --force`: автоматически выбирает вариант "1" (без возврата секретов)

## 8. Чек-лист первого запуска

- [ ] `aia attach --path /Users/.../<project>` — стек поднят, workspace примонтирован
- [ ] 🆕 Если обнаружены чувствительные файлы — выполнена миграция через `aia vault-store`
- [ ] Ссылка с токеном открыта (или чистый URL при `no_auth`) — UI доступен
- [ ] Workspace указан как `/workspace/<project>`
- [ ] Провайдер подключён через `secrets-proxy`
- [ ] Тестовый запрос в чате получил ответ
- [ ] `aia audit` показывает события

## 9. Управление несколькими проектами

Если запущено несколько проектов, `aia url` выведет таблицу:

```
🔗 Активные DSH-инстансы:
┌──────────────────────┬──────────────────────────────────────────────┬────────┐
│ Проект               │ URL                                          │ Offset │
├──────────────────────┼──────────────────────────────────────────────┼────────┤
│ skill_processor      │ http://127.0.0.1:3080/                       │ 0      │
│ kaiten-api           │ http://127.0.0.1:3083/?token=MKSF...         │ 3      │
└──────────────────────┴──────────────────────────────────────────────┴────────┘
```

Для получения URL конкретного проекта используйте:

```bash
aia url --container <project>-dsh
```

или

```bash
aia url --port-offset <N>
```

## 10. Безопасная очистка

**НЕ используйте:**

```bash
docker rm -f $(docker ps -aq)  # ОПАСНО: удалит ВСЕ контейнеры на хосте
```

**Безопасная очистка только следов AIA:**

```bash
docker rm -f $(docker ps -aq --filter "name=skill_processor") 2>/dev/null || true
docker rm -f $(docker ps -aq --filter "name=kaiten-api") 2>/dev/null || true
docker rm -f $(docker ps -aq --filter "name=ai-platform") 2>/dev/null || true
docker rm -f $(docker ps -aq --filter "name=aia-platform") 2>/dev/null || true
docker network prune -f
```

Или просто:

```bash
aia stop --force
```

## 11. Аудит: внутреннее устройство и обслуживание

Раздел для разработчика CLI. Пользователю достаточно знать раздел 6.

### 11.1. Где хранятся записи аудита

Файл аудита лежит на хосте, а не внутри контейнера. Путь вычисляется динамически из переменной `$BUNDLE_DIR`:

```
$BUNDLE_DIR/logs/audit.jsonl
```

Где `$BUNDLE_DIR` — родительская директория от `SCRIPT_DIR`, который в свою очередь определяется через `readlink` симлинка `/usr/local/bin/aia`.

Фактический путь в текущей установке:

```
/Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl
```

⚠️ Существует также файл `audit-logger/logs/audit.jsonl` — это legacy-путь или volume контейнера. Текущая реализация `cmd_audit()` его не читает.

### 11.2. Формат записей

Каждая строка файла — отдельный JSON-объект (формат JSONL — JSON Lines):

```json
{"timestamp":"2026-12-03T14:16:24.965755Z","service":null,"action":null,"status":"failure"}
{"timestamp":"2026-12-03T19:57:11.663583Z","service":null,"action":null,"status":"success"}
```

Поля:

| Поле      | Тип                       | Описание              |
| --------- | ------------------------- | --------------------- |
| timestamp | ISO 8601 с timezone (UTC) | Время события         |
| service   | string \| null            | Имя сервиса-источника |
| action    | string \| null            | Выполненное действие  |
| status    | "success" \| "failure"    | Результат выполнения  |

### 11.3. Как устроена команда `aia audit`

Внутри скрипта `/usr/local/bin/aia` функция `cmd_audit` работает так:

```bash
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
```

Ключевые моменты:

- Дефолтное количество строк — 50 (`${1:-50}`)
- Если `jq` установлен — вывод форматируется в компактный JSON с нужными полями
- Если `jq` отсутствует — выводятся сырые строки
- Если файл отсутствует — команда завершается с ошибкой (не создаёт файл автоматически)

### 11.4. Как обнулить журнал аудита

Иногда нужно воспроизвести сценарий «пустого аудита» (например, для тестов). Файл нужно очистить, но не удалить — иначе `cmd_audit` выдаст ошибку «Файл аудита не найден».

**Правильный способ (с бэкапом):**

```bash
# 1. Бэкап
cp /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl \
   /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl.bak

# 2. Очистка (сохраняет сам файл, обнуляет содержимое)
: > /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl

# 3. Проверка
aia audit
```

Ожидаемый вывод после очистки:

```
Последние 50 событий аудита:
(пусто)
```

**Восстановление из бэкапа:**

```bash
mv /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl.bak \
   /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl
```

### 11.5. Диагностика пути

Если путь к файлу неизвестен (например, после переноса бандла), определить его можно двумя командами:

```bash
# 1. Куда ведёт симлинк aia
ls -la /usr/local/bin/aia

# 2. Реальный путь, который использует скрипт (через bash -x)
bash -x /usr/local/bin/aia audit 2>&1 | grep -E "audit\.jsonl" | head -3
```

Пример вывода:

```
+ local log_file=/Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl
+ tail -n 50 /Users/andrejabramov/Desktop/projects/ai-platform/logs/audit.jsonl
```

```

---

```
