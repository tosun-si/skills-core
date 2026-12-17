---
name: python-pydantic-settings
description: Conventions for managing configuration and environment variables in Python with pydantic-settings (v2) — one typed, validated, immutable Settings class per app, env prefix, nested settings with a delimiter, SecretStr for secrets, .env only for local dev, a cached get_settings() factory instead of a module-level global, injection into FastAPI/Typer, and overriding settings in tests. Trigger when a Python project reads os.environ / os.getenv, needs config per environment (dev/qua/prd), handles secrets or env vars, or when adding pydantic-settings. For general typing and Pydantic models see python-typing-models.
---

# Python configuration with pydantic-settings

## Context

Configuration (env vars, `.env`, secrets) is **untrusted input**: it is parsed
and validated **once, at startup**, into a typed immutable object, and the app
fails fast if it is wrong. We use `pydantic-settings` for that — never
`os.environ[...]` / `os.getenv(...)` scattered in the code.

When it's needed: as soon as the app reads **any** env var or has values that
differ per environment. A 30-line script with one argument doesn't need it — a
Typer option is enough (see the `python-typer-cli` skill).

Model conventions (validators, `Field`, `Literal`) follow
the `python-typing-models` skill.

```bash
uv add pydantic-settings
```

## The Settings class

```python
# src/<package>/settings.py
from functools import lru_cache
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, HttpUrl, PositiveInt, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class BigQuerySettings(BaseModel):              # nested group: BaseModel, not BaseSettings
    model_config = ConfigDict(frozen=True)

    project_id: str
    dataset: str
    location: Literal["EU", "US", "europe-west1"] = "EU"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="MYAPP_",                    # MYAPP_ENV, MYAPP_LOG_LEVEL, …
        env_nested_delimiter="__",              # MYAPP_BIGQUERY__PROJECT_ID
        env_file=".env",                        # local dev only; real env vars win
        env_file_encoding="utf-8",
        extra="ignore",                         # other MYAPP_* vars / .env keys don't break
        frozen=True,
        case_sensitive=False,
    )

    env: Literal["local", "dev", "qua", "prd"]
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    api_base_url: HttpUrl
    request_timeout_s: Annotated[float, Field(gt=0, le=300)] = 30.0
    max_workers: PositiveInt = 4
    api_token: SecretStr                        # never logged, .get_secret_value() at use site
    allowed_origins: tuple[str, ...] = ()       # env var as JSON: '["https://a","https://b"]'
    bigquery: BigQuerySettings

    @field_validator("api_base_url")
    @classmethod
    def _require_https(cls, v: HttpUrl) -> HttpUrl:
        if v.scheme != "https":
            raise ValueError("api_base_url must be https")
        return v


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # values come from the environment
```

### Rules

- **One root `Settings` per app**, grouped with nested `BaseModel`s when it grows
  (`bigquery`, `gcs`, `auth`). Nested groups are `BaseModel`, not `BaseSettings`.
- **`env_prefix`** always — avoids collisions (`ENV`, `PORT`, `DEBUG` are taken
  by half the ecosystem).
- **Required = no default.** A missing required var must crash at startup, not
  produce `None` at 3 am. Don't give prod-looking defaults to URLs, project ids,
  buckets.
- **Typed and constrained**: `Literal` for env names/levels, `HttpUrl`,
  `PositiveInt`, `Field(gt=..)`, `DirectoryPath` / `FilePath` when a path must exist.
- **Secrets are `SecretStr`** (repr is `'**********'`), unwrapped with
  `.get_secret_value()` only where they're used. In GCP, inject them as env vars
  from Secret Manager (Cloud Run `--set-secrets`) — the app doesn't call the
  Secret Manager API just to read config.
- **`frozen=True`**: settings don't change at runtime.
- **`.env` is local-dev only** and gitignored; commit a `.env.example` (or rely on
  the project's `.envrc` — see the `python-uv-direnv` and `direnv-local-env` skills). Real environment variables
  always override the file.
- Complex types from env vars are **JSON** (`MYAPP_ALLOWED_ORIGINS='["a","b"]'`)
  or nested keys via `__`.

### No module-level global — a cached factory

```python
settings = Settings()   # ❌ runs at import: tests/imports crash without env vars
```

Use `get_settings()` (cached with `lru_cache`) and call it **in the shell only**
(entry point, composition, FastAPI dependency). The functional core never imports
settings: it receives the **values** it needs as parameters (see
the `python-functional-style` skill).

```python
# ✅ entry point resolves settings, passes plain values down
def main() -> None:
    settings = get_settings()
    configure_logging(settings.log_level)
    run_pipeline(project_id=settings.bigquery.project_id, dataset=settings.bigquery.dataset)
```

### Injection

**FastAPI** — as a dependency, so tests override it:

```python
SettingsDep = Annotated[Settings, Depends(get_settings)]

@router.get("/health")
def health(settings: SettingsDep) -> dict[str, str]:
    return {"env": settings.env}
```

**Typer** — resolve in the callback/command; CLI options override settings
explicitly (`timeout or settings.request_timeout_s`). Don't make every setting a
CLI option.

**Batch job** (e.g. Cloud Run Job) taking a JSON payload as a CLI argument:
parse the payload into a Pydantic model in the entry point
(`Payload.model_validate_json(raw)`); env-level config still goes in a `Settings`
class like the one above.

## Testing

```python
@pytest.fixture
def settings() -> Settings:
    return Settings(                 # explicit values, no env, no .env file
        _env_file=None,
        env="local",
        api_base_url="https://api.test",
        api_token="t",
        bigquery={"project_id": "p", "dataset": "d"},
    )

def test_given_http_url_when_load_settings_then_error(monkeypatch: pytest.MonkeyPatch) -> None:
    # Given
    for key, value in {
        "MYAPP_ENV": "dev",
        "MYAPP_API_BASE_URL": "http://insecure",
        "MYAPP_API_TOKEN": "t",
        "MYAPP_BIGQUERY__PROJECT_ID": "p",
        "MYAPP_BIGQUERY__DATASET": "d",
    }.items():
        monkeypatch.setenv(key, value)
    # When / Then
    with pytest.raises(ValidationError):
        Settings(_env_file=None)
```

- FastAPI: `app.dependency_overrides[get_settings] = lambda: settings`.
- If something called `get_settings()` in a test, `get_settings.cache_clear()` in
  a fixture teardown.

## Review checklist

- [ ] No `os.environ` / `os.getenv` outside `settings.py`
- [ ] `env_prefix` set; nested groups with `env_nested_delimiter="__"`
- [ ] Required values have no default; types are constrained
- [ ] Secrets are `SecretStr`, never logged, never defaulted
- [ ] `frozen=True`; `get_settings()` cached; no instantiation at import time
- [ ] Core functions receive values, not the `Settings` object
- [ ] `.env` gitignored, `.env.example` committed
