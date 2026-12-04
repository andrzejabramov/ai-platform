"""FastAPI-приложение secrets-proxy.

Эндпоинты:
- GET /health          — liveness-проба, без аутентификации
- ANY /proxy/{upstream}/{path:path} — пересылка (требует X-Proxy-Key)

Аутентификация proxy — shared-secret в заголовке X-Proxy-Key.
Сравнение — secrets.compare_digest (constant-time, защита от timing-атак).
"""

from __future__ import annotations

import logging
import secrets
from contextlib import asynccontextmanager
from typing import AsyncIterator

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse, Response

from app.config import settings
from app.forward import forward_request
from app.upstreams import UpstreamsRegistry, load_upstreams

logger = logging.getLogger("secrets_proxy")


# ---------- lifespan: загрузка upstream'ов при старте ----------


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    logger.info("Старт secrets-proxy, загрузка %s", settings.upstreams_file)
    registry = load_upstreams(settings.upstreams_file)
    app.state.registry = registry
    logger.info("Загружено upstream'ов: %s", ", ".join(registry.names()))
    yield
    logger.info("Остановка secrets-proxy")


app = FastAPI(
    title="secrets-proxy",
    description="Credential-injecting proxy для ai_assistant",
    version="0.1.0",
    lifespan=lifespan,
)


# ---------- аутентификация ----------


def _constant_time_eq(a: str, b: str) -> bool:
    # compare_digest работает с bytes/str, но требует одинаковой «природы».
    # Обе строки кодируем в utf-8 — так длина тоже сравнивается constant-time.
    return secrets.compare_digest(a.encode("utf-8"), b.encode("utf-8"))


async def require_proxy_key(
    x_proxy_key: str | None = Header(default=None, alias="X-Proxy-Key"),
) -> None:
    """Проверить shared-secret proxy.

    401 — заголовок не передан (клиент не аутентифицировался).
    403 — заголовок передан, но неверный (не раскрываем детали).
    """
    if not x_proxy_key:
        raise HTTPException(status_code=401, detail="X-Proxy-Key required")
    if not _constant_time_eq(x_proxy_key, settings.proxy_key):
        logger.warning("Неверный X-Proxy-Key с %s", "клиента")
        raise HTTPException(status_code=403, detail="Invalid X-Proxy-Key")


# ---------- health ----------


@app.get("/health")
async def health() -> dict[str, str]:
    """Liveness-проба. Без аутентификации, чтобы docker/K8s могли проверять."""
    return {"status": "ok"}


# ---------- основной proxy-эндпоинт ----------


@app.api_route(
    "/proxy/{upstream}/{path:path}",
    methods=["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"],
    dependencies=[Depends(require_proxy_key)],
)
async def proxy(
    upstream: str,
    path: str,
    request: Request,
) -> Response:
    """Переслать запрос в upstream с инъекцией заголовков."""
    registry: UpstreamsRegistry = request.app.state.registry
    spec = registry.get(upstream)
    if spec is None:
        # Не раскрываем список доступных upstream'ов — просто 404.
        raise HTTPException(status_code=404, detail=f"Unknown upstream: {upstream}")

    method = request.method
    raw_path = "/" + path if not path.startswith("/") else path
    query = request.url.query

    if not spec.allows(method, raw_path):
        raise HTTPException(
            status_code=405,
            detail=f"Method/path not allowed for upstream '{upstream}'",
        )

    body = await request.body()
    request_headers = dict(request.headers)

    return await forward_request(
        upstream=spec,
        method=method,
        raw_path=raw_path,
        query=query,
        request_headers=request_headers,
        body=body,
        settings=settings,
    )


# ---------- глобальный обработчик ошибок ----------


@app.exception_handler(HTTPException)
async def http_exception_handler(_request: Request, exc: HTTPException) -> JSONResponse:
    # Единый формат ошибок: {"detail": "..."} — как у FastAPI по умолчанию,
    # но логируем 5xx отдельно, чтобы 502/504 не терялись.
    if exc.status_code >= 500:
        logger.error("HTTP %d: %s", exc.status_code, exc.detail)
    return JSONResponse(
        status_code=exc.status_code,
        content={"detail": exc.detail},
    )
