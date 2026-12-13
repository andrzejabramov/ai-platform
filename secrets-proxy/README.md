# secrets-proxy

Credential-injecting proxy для проекта ai_assistant.
Backend ходит на `/proxy/<upstream>/<path>`, proxy подставляет нужный
заголовок и пересылает в реальный API. Токены живут только в `.env`
этого проекта.

## Запуск (dev)

1. `docker network create ai_stack` — один раз на машине
2. `cp .env.example .env` и заполнить `PROXY_KEY`, `TODOIST_API_TOKEN`, `MCP_TOKEN`
3. `docker compose up -d --build`
4. Проверка:
   - `curl http://127.0.0.1:8090/health`
   - `curl -H "X-Proxy-Key: $PROXY_KEY" http://127.0.0.1:8090/proxy/todoist/api/v1/tasks`

## Использование из backend

В `ai_assistant/docker-compose.yml` backend должен быть в сети `ai_stack`
и ходить на `http://secrets-proxy:8080`. В `config.py` backend:
`SECRETS_SOURCE=proxy`, `PROXY_URL=http://secrets-proxy:8080`,
`PROXY_KEY=<то же значение, что в secrets-proxy/.env>`.

## Переиспользование для других проектов

Скопировать папку, поправить `upstreams.yaml` и `.env`, `docker compose up -d`.
