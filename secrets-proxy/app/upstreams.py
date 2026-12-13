"""Загрузка, валидация и компиляция upstreams.yaml.

Результат — UpstreamsRegistry, который forward.py использует для:
1. Поиска upstream по имени
2. Проверки (method, path) по allowlist
3. Формирования заголовков с инъекцией токенов
"""

from __future__ import annotations

import re
from pathlib import Path
from typing import Iterable
from urllib.parse import urlparse

import yaml
from pydantic import BaseModel, Field, field_validator, model_validator

from app.config import Settings


class AuthSpec(BaseModel):
    header: str = "Authorization"
    value: str  # например "Bearer ${TODOIST_API_TOKEN}"

    @field_validator("header")
    @classmethod
    def _header_not_empty(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("auth.header не может быть пустым")
        return v

    @field_validator("value")
    @classmethod
    def _value_not_empty(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("auth.value не может быть пустым")
        return v


class AllowSpec(BaseModel):
    methods: list[str] = Field(default_factory=list)
    paths: list[str] = Field(default_factory=list)

    @field_validator("methods")
    @classmethod
    def _normalize_methods(cls, v: list[str]) -> list[str]:
        allowed = {"GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"}
        result: list[str] = []
        for m in v:
            mu = m.upper()
            if mu not in allowed:
                raise ValueError(f"Недопустимый HTTP-метод в allow.methods: {m}")
            result.append(mu)
        if not result:
            raise ValueError("allow.methods не может быть пустым")
        return result

    @field_validator("paths")
    @classmethod
    def _validate_paths(cls, v: list[str]) -> list[str]:
        if not v:
            raise ValueError("allow.paths не может быть пустым")
        for p in v:
            if not p.startswith("/"):
                raise ValueError(f"allow.paths: путь должен начинаться с '/': {p}")
        return v


class UpstreamSpec(BaseModel):
    name: str
    target: str
    auth: AuthSpec
    allow: AllowSpec
    log_body: bool = False

    @field_validator("name")
    @classmethod
    def _name_ok(cls, v: str) -> str:
        if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", v):
            raise ValueError(
                f"upstream.name '{v}' должен быть lowercase [a-z0-9_-] "
                "и начинаться с буквы/цифры"
            )
        return v

    @field_validator("target")
    @classmethod
    def _target_ok(cls, v: str) -> str:
        parsed = urlparse(v)
        if parsed.scheme not in ("http", "https"):
            raise ValueError(f"target должен быть http(s)://, получено: {v}")
        if not parsed.netloc:
            raise ValueError(f"target без хоста: {v}")
        return v.rstrip("/")


class UpstreamsConfig(BaseModel):
    upstreams: list[UpstreamSpec]

    @model_validator(mode="after")
    def _unique_names(self) -> "UpstreamsConfig":
        seen: set[str] = set()
        for u in self.upstreams:
            if u.name in seen:
                raise ValueError(f"Дублируется upstream.name: {u.name}")
            seen.add(u.name)
        return self


class CompiledUpstream:
    """Runtime-представление upstream'а с скомпилированными regex."""

    def __init__(self, spec: UpstreamSpec):
        self.spec = spec
        self.name = spec.name
        self.target = spec.target
        self.methods = frozenset(spec.allow.methods)
        self.log_body = spec.log_body
        self._path_patterns: list[re.Pattern[str]] = [
            self._compile_pattern(p) for p in spec.allow.paths
        ]

    @staticmethod
    def _compile_pattern(pattern: str) -> re.Pattern[str]:
        # '*' -> '.*' (совпадает с '/' тоже — осознанно для proxy).
        # re.escape в Python 3.7+ не трогает '/', так что путь остаётся читаемым.
        escaped = re.escape(pattern).replace(r"\*", ".*")
        return re.compile(f"^{escaped}$")

    def allows(self, method: str, path: str) -> bool:
        if method.upper() not in self.methods:
            return False
        return any(rx.match(path) for rx in self._path_patterns)

    def build_headers(self, settings: Settings) -> dict[str, str]:
        """Подставить ${NAME} в auth.value и вернуть заголовки.

        Каждый ${NAME} резолвится через settings.get_secret — если
        секрет не задан, будет KeyError (fail-fast, чтобы не отправить
        пустой Authorization).
        """

        def repl(match: re.Match[str]) -> str:
            return settings.get_secret(match.group(1))

        value = re.sub(r"\$\{([A-Z0-9_]+)\}", repl, self.spec.auth.value)
        return {self.spec.auth.header: value}


class UpstreamsRegistry:
    def __init__(self, upstreams: Iterable[CompiledUpstream]):
        self._by_name = {u.name: u for u in upstreams}

    def get(self, name: str) -> CompiledUpstream | None:
        return self._by_name.get(name)

    def names(self) -> list[str]:
        return sorted(self._by_name.keys())

    def __contains__(self, name: str) -> bool:
        return name in self._by_name


def load_upstreams(path: Path) -> UpstreamsRegistry:
    if not path.is_file():
        raise FileNotFoundError(f"upstreams.yaml не найден: {path}")
    with path.open("r", encoding="utf-8") as f:
        raw = yaml.safe_load(f)
    if not isinstance(raw, dict) or "upstreams" not in raw:
        raise ValueError(f"{path}: ожидается корневой ключ 'upstreams' со списком")
    config = UpstreamsConfig.model_validate(raw)
    return UpstreamsRegistry(CompiledUpstream(spec) for spec in config.upstreams)
