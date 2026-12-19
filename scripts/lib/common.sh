# ==============================================================================
# lib/common.sh — цвета, утилиты вывода, глобальные переменные, help
# ==============================================================================

# Глобальные пути (вычисляются относительно SCRIPT_DIR, который устанавливается в aia.sh)
BUNDLE_DIR="$(dirname "$SCRIPT_DIR")"
COMPOSE_FILE="$BUNDLE_DIR/docker-compose.yml"
OVERRIDES_DIR="$BUNDLE_DIR/overrides"
DOCS_DIR="$BUNDLE_DIR/docs"
PROJECTS_ROOT="${PROJECTS_ROOT:-/Users/andrejabramov/Desktop/projects}"

# Цвета
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
BLUE=$'\033[1;36m'
NC=$'\033[0m'

# Утилиты вывода
print_error()   { echo -e "${RED}Ошибка: $1${NC}" >&2; }
print_success() { echo -e "${GREEN}✅ $1${NC}"; }
print_info()    { echo -e "${BLUE}ℹ️  $1${NC}"; }
print_warning() { echo -e "${YELLOW}⚠️  $1${NC}"; }

# Справка
cmd_help() {
    cat << HELPEOF
${BLUE}AIA CLI${NC} – управление инфраструктурной оболочкой для AI-агентов

${YELLOW}Использование:${NC}
  aia [--force] <команда> [аргументы]

${GREEN}Основные команды:${NC}
  start                   Запустить базовую инфраструктуру (редко)
  stop                    Остановить контейнеры (спросит о проектных стеках)
  attach --path <path>    Подключить проект (автоматически ищет offset)
  detach --path <path>    Отключить проект
  use-creds <project>     Обновить креды в secrets-proxy из .env проекта
  dsh-help                Показать справку по настройке DeepSeek Harness
  help                    Показать эту справку
  url [--all]             Показать ссылку на DSH (или таблицу всех URL)
  audit [N]               Показать последние N событий аудита

${YELLOW}Глобальные флаги:${NC}
  --force, -f             Автоматически выбирать рекомендуемое действие
                          в интерактивных prompts (зависит от команды)

${YELLOW}Примеры:${NC}
  aia attach --path /Users/.../projects/skill_processor
  aia attach --path /Users/.../projects/skill_processor --force
  aia url --all
  aia stop --force
HELPEOF
}
