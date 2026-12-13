"""Пересылка запросов в upstream с инъекцией заголовков.

Безопасность:
- path нормализуется, '..' и '//' запрещены (защита от path traversal)
- итоговый URL проверяется: он должен начинаться с target + '/'
- заголовки из upstream.build_headers НЕ логируются
- тело запроса/ответа не логируется, если log_body=False
"""

from __future__ import annotations

import logging
import re
from urllib.parse import urlparse

import httpx
from fastapi import HTTPException
from fastapi.responses import Response

from app.config import Settings
from app.upstreams import CompiledUpstream

logger = logging.getLogger("secrets_proxy.forward")

# Таймауты: connect короткий, read — с запасом на медленные API.
DEFAULT_TIMEOUT = httpx.Timeout(connect=5.0, read=30.0, write=30.0, pool=5.0)

# Заголовки, которые НЕ пробрасываем в upstream:
# - hop-by-hop и служебные
# - X-Proxy-Key (это внутренний секрет proxy, upstream его видеть не должен)
# - Host: httpx выставит сам по итоговому URL
DROP_REQUEST_HEADERS = frozenset(
    {
        "host",
        "x-proxy-key",
        "connection",
        "keep-alive",
        "proxy-authenticate",
        "proxy-authorization",
        "te",
        "trailer",
        "transfer-encoding",
        "upgrade",
        "content-length",  # httpx посчитает сам
    }
)

# Заголовки ответа, которые не отдаём клиенту (Content-Length пересчитает Starlette).
DROP_RESPONSE_HEADERS = frozenset(
    {
        "content-length",
        "transfer-encoding",
        "connection",
        "keep-alive",
        "content-encoding",  # httpx на proxy уже распаковал тело
    }
)

# Разрешённые символы в пути после upstream-префикса.
# Всё остальное (включая '%') — 400. Это жёстче, чем RFC, но для proxy безопаснее.
_PATH_RE = re.compile(r"^[A-Za-z0-9\-._~:/?#\[\]@!$&'()+,;=]*$")


def sanitize_path(raw_path: str) -> str:
    """Нормализовать путь из URL. Бросает HTTPException(400) при опасном вводе.

    Правила:
    - пустой путь -> "/"
    - запрещены '..' (path traversal) и '//' (double slash)
    - запрещены непечатные/не-ASCII символы (whitelist символов)
    - результат всегда начинается с '/'
    """
    if not raw_path:
        return "/"
    if not raw_path.startswith("/"):
        raw_path = "/" + raw_path
    if ".." in raw_path:
        raise HTTPException(status_code=400, detail="Запрещён '..' в пути")
    if "//" in raw_path:
        raise HTTPException(status_code=400, detail="Запрещён '//' в пути")
    if not _PATH_RE.match(raw_path):
        raise HTTPException(status_code=400, detail="Недопустимые символы в пути")
    return raw_path


def build_target_url(upstream: CompiledUpstream, path: str, query: str) -> str:
    """Склеить target + path + query и проверить, что URL не «уехал» с target.

    Защита: даже если санитайз пропустил что-то, итоговый URL обязан
    начинаться с target + '/'. Иначе — 400.
    """
    base = upstream.target.rstrip("/")
    url = f"{base}{path}"
    if query:
        url = f"{url}?{query}"

    parsed_target = urlparse(base)
    parsed_url = urlparse(url)
    if (
        parsed_url.scheme != parsed_target.scheme
        or parsed_url.netloc != parsed_target.netloc
    ):
        raise HTTPException(status_code=400, detail="Итоговый URL вне target")
    if not url.startswith(base + "/") and url != base:
        raise HTTPException(status_code=400, detail="Итоговый URL вне target")

    return url


def filter_request_headers(headers: dict[str, str]) -> dict[str, str]:
    return {k: v for k, v in headers.items() if k.lower() not in DROP_REQUEST_HEADERS}


def filter_response_headers(headers: httpx.Headers) -> dict[str, str]:
    return {k: v for k, v in headers.items() if k.lower() not in DROP_RESPONSE_HEADERS}


def merge_headers_case_insensitive(
    base: dict[str, str], overrides: dict[str, str]
) -> dict[str, str]:
    """Слить два набора заголовков case-insensitively, overrides побеждают.

    Нужно, потому что httpx/Starlette нормализуют имена в lowercase,
    а upstreams.yaml может задавать Authorization с большой буквы.
    Без этого в outgoing_headers окажутся ОБА варианта, и httpx
    отправит клиенту не тот, который мы хотели.
    """
    result = dict(base)
    for k, v in overrides.items():
        for existing in list(result.keys()):
            if existing.lower() == k.lower():
                del result[existing]
        result[k] = v
    return result


async def forward_request(
    *,
    upstream: CompiledUpstream,
    method: str,
    raw_path: str,
    query: str,
    request_headers: dict[str, str],
    body: bytes,
    settings: Settings,
) -> Response:
    """Переслать запрос в upstream и вернуть ответ клиенту.

    - Инъекция auth-заголовков через upstream.build_headers(settings)
    - X-Proxy-Key и hop-by-hop заголовки вычищаются
    - Тело и заголовки не логируются, если log_body=False
    """
    path = sanitize_path(raw_path)
    url = build_target_url(upstream, path, query)

    outgoing_headers = filter_request_headers(request_headers)
    try:
        outgoing_headers = merge_headers_case_insensitive(
            outgoing_headers, upstream.build_headers(settings)
        )
    except KeyError as e:
        # Секрет не задан — это конфиг-ошибка, а не вина клиента. 502.
        logger.error("Секрет не задан для upstream=%s: %s", upstream.name, e)
        raise HTTPException(
            status_code=502,
            detail=f"upstream '{upstream.name}' не сконфигурирован (нет секрета)",
        )

    logger.info(
        "proxy -> %s %s %s",
        upstream.name,
        method,
        url,
    )
    if upstream.log_body:
        logger.debug("proxy body: %s", body[:500])

    try:
        async with httpx.AsyncClient(
            timeout=DEFAULT_TIMEOUT, follow_redirects=False
        ) as client:
            resp = await client.request(
                method=method,
                url=url,
                headers=outgoing_headers,
                content=body if body else None,
            )
    except httpx.TimeoutException:
        logger.warning("Timeout: %s %s", method, url)
        raise HTTPException(status_code=504, detail="Upstream timeout")
    except httpx.HTTPError as e:
        logger.warning("Upstream error: %s %s: %s", method, url, e)
        raise HTTPException(
            status_code=502, detail=f"Upstream error: {e.__class__.__name__}"
        )

    logger.info(
        "proxy <- %s %s %s -> %s (%d bytes)",
        upstream.name,
        method,
        url,
        resp.status_code,
        len(resp.content),
    )

    return Response(
        content=resp.content,
        status_code=resp.status_code,
        headers=filter_response_headers(resp.headers),
        media_type=resp.headers.get("content-type"),
    )
