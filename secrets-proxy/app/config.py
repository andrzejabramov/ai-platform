"""Настройки secrets-proxy. Читаются из .env, валидируются при старте."""

from pathlib import Path
from typing import Literal

from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # --- сервер ---
    proxy_listen_port: int = 8080
    log_level: Literal["debug", "info", "warning", "error"] = "info"

    # --- аутентификация самого proxy ---
    # Backend присылает X-Proxy-Key, proxy сверяет с этим значением.
    proxy_key: str

    # --- upstream-токены (подставляются в заголовки в forward.py) ---
    todoist_api_token: str = ""
    mcp_token: str = ""
    polza_api_key: str = ""

    # --- путь к декларации upstream'ов ---
    upstreams_file: Path = Path("/app/upstreams.yaml")

    @field_validator("proxy_key")
    @classmethod
    def _proxy_key_not_empty(cls, v: str) -> str:
        if not v or not v.strip():
            raise ValueError(
                "PROXY_KEY пуст. Сгенерируй: openssl rand -hex 32 и положи в .env"
            )
        if len(v) < 32:
            raise ValueError(
                f"PROXY_KEY слишком короткий ({len(v)} символов). Минимум 32."
            )
        return v

    @model_validator(mode="after")
    def _upstreams_file_exists(self) -> "Settings":
        if not self.upstreams_file.is_file():
            raise ValueError(
                f"UPSTREAMS_FILE не найден: {self.upstreams_file}. "
                "Проверь volume-монтирование в docker-compose.yml."
            )
        return self

    def get_secret(self, name: str) -> str:
        """Вернуть значение секрета по имени переменной из upstreams.yaml.

        Используется для подстановки ${TODOIST_API_TOKEN} / ${MCP_TOKEN}.
        Бросает KeyError, если секрет не задан — чтобы не отправить
        запрос с пустым Authorization.
        """
        value = getattr(self, name.lower(), "")
        if not value:
            raise KeyError(
                f"Секрет {name} не задан в .env secrets-proxy. "
                f"Добавь {name}=... и перезапусти контейнер."
            )
        return value


settings = Settings()
