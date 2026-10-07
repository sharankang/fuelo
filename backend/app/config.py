"""Backend settings, loaded from backend/.env via pydantic-settings."""

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg2://localhost:5432/fuelo"
    ml_service_url: str = "http://127.0.0.1:8001"
    jwt_secret: str = "dev-only-change-me"
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 60 * 24 * 30

    # Browser origins allowed to call the API. A Flutter web dev server picks a
    # random port on each run, so the defaults cover the usual localhost forms
    # and CORS_ALLOW_ORIGIN_REGEX widens that to any localhost port.
    #
    # Only the web build needs this. Android does not send an Origin header, so
    # none of it affects the phone.
    cors_allow_origins: list[str] = [
        "http://localhost:8080",
        "http://127.0.0.1:8080",
    ]
    cors_allow_origin_regex: str = r"http://(localhost|127\.0\.0\.1)(:\d+)?"

    @property
    def cors_origin_list(self) -> list[str]:
        """Accept CORS_ALLOW_ORIGINS as JSON or as a comma-separated string."""
        value = self.cors_allow_origins
        if isinstance(value, str):
            return [part.strip() for part in value.split(",") if part.strip()]
        return list(value)


settings = Settings()
