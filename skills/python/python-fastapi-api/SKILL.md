---
name: python-fastapi-api
description: Conventions for building HTTP APIs in Python with FastAPI — app factory with lifespan, APIRouter per resource, Pydantic request/response schemas with response_model, Annotated dependencies (settings, clients, auth) overridable in tests, thin routes that delegate to pure business functions, domain exceptions mapped to HTTP errors in one place, sync vs async rules, health endpoint, uvicorn entrypoint and TestClient tests. Trigger when creating a REST API or HTTP service in Python, adding an endpoint/router, structuring a FastAPI project, handling API errors or dependencies, or reviewing FastAPI code. For CLIs use python-typer-cli.
---

# FastAPI APIs

## Context

All our Python HTTP APIs use **FastAPI**. FastAPI is the **shell**: it parses and
validates the request, calls business code, renders the response. Business rules
live outside the routes (pure functions, see
the `python-functional-style` skill). Schemas follow
the `python-typing-models` skill; configuration follows
the `python-pydantic-settings` skill.

```bash
uv add "fastapi[standard]"        # fastapi + uvicorn + httpx (TestClient)
```

## Where this layer lives

The project layout comes from the architecture skill, not from this one:

- **Service with persistence or real business logic** → the
  `python-hexagonal-clean-archi` skill: routers, Pydantic schemas, error handlers
  and `dependencies.py` live in `infrastructure/adapters/http/`, `create_app()` in
  `infrastructure/main.py`, adapters are built in `composition_root.py`.
- **Thin API over a tool core** (same operations as a CLI) → the
  `python-hexagonal-flat` skill: `api.py` is one more entrypoint over the same
  `Services`, beside `cli.py`.

This skill covers the FastAPI layer itself. File names below (`app.py`,
`routers/orders.py`, `errors.py`) are placeholders for those locations. The
domain / application / core code **never imports `fastapi`**.

## App factory + lifespan

```python
# api/app.py
from collections.abc import AsyncIterator, Callable
from contextlib import AbstractAsyncContextManager, asynccontextmanager

from fastapi import FastAPI

type Lifespan = Callable[[FastAPI], AbstractAsyncContextManager[None]]

@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    root = CompositionRoot(get_settings())   # builds clients + adapters, once
    app.state.root = root
    yield
    root.close()

def create_app(*, lifespan: Lifespan | None = lifespan) -> FastAPI:   # tests pass None
    app = FastAPI(title="orders-api", version=__version__, lifespan=lifespan)
    app.include_router(health.router)
    app.include_router(orders.router, prefix="/v1/orders", tags=["orders"])
    register_exception_handlers(app)
    return app

app = create_app()   # target for `uvicorn <package>.api.app:app`
```

- **`lifespan`** for startup/shutdown (clients, pools); never `@app.on_event`.
- Long-lived clients and adapters are built once in `lifespan` (through the
  composition root), exposed via dependencies — not per request, not module globals.

## Routes are thin

```python
# api/routers/orders.py
router = APIRouter()

@router.post("", status_code=status.HTTP_201_CREATED)
def create_order(payload: OrderCreate, repo: RepoDep, today: TodayDep) -> OrderOut:
    order = place_order(payload.to_domain(), repo=repo, today=today)   # core/service
    return OrderOut.from_domain(order)

@router.get("/{order_id}")
def get_order(order_id: OrderIdPath, repo: RepoDep) -> OrderOut:
    order = repo.get(order_id)
    if order is None:
        raise OrderNotFound(order_id)
    return OrderOut.from_domain(order)
```

- A route: **parse → call one service/core function → map to response**. No
  business `if`s, no SQL, no loops over data.
- **Return type annotation = response model** (FastAPI uses it for validation,
  filtering and OpenAPI). Use `response_model=` only when the returned object's
  type differs from the documented one.
- Explicit `status_code` for non-200 success (201, 204).
- Separate **input** and **output** schemas (`OrderCreate`, `OrderOut`) —
  never return the input model or an ORM object; output models never leak
  internal fields or secrets.
- Input schemas: `extra="forbid"`. Path/query constraints with `Annotated`:
  `OrderIdPath = Annotated[str, Path(pattern=r"^ord_[a-z0-9]{12}$")]`,
  `Limit = Annotated[int, Query(ge=1, le=500)]`.
- Lists are paginated (`limit`/`cursor`), never unbounded.
- Version the URL prefix (`/v1`).

## Dependencies with `Annotated`

```python
# api/dependencies.py
SettingsDep = Annotated[Settings, Depends(get_settings)]

def get_root(request: Request) -> CompositionRoot:
    return request.app.state.root

def get_repo(root: Annotated[CompositionRoot, Depends(get_root)]) -> OrderRepository:
    return root.order_repository

def get_today() -> date:
    return date.today()

RepoDep = Annotated[OrderRepository, Depends(get_repo)]   # typed by the port
TodayDep = Annotated[date, Depends(get_today)]
```

- Always `Annotated[T, Depends(fn)]` aliases — reused across routes, typed, no
  `= Depends()` defaults.
- Dependencies **hand out** what the composition root built in `lifespan`; they
  never instantiate adapters or clients per request. Routes receive ports or
  plain values.
- Non-deterministic inputs (`today`, ids) are dependencies → trivially
  overridable in tests.
- Auth (IAP header, bearer token) is a dependency (`CurrentUser`) applied per
  router: `APIRouter(dependencies=[Depends(require_user)])`.

## Errors: one mapping, at the edge

The core raises **domain exceptions**; the API maps them to HTTP in one place.
Routes don't `try/except` to build responses.

```python
# api/errors.py
_STATUS: dict[type[DomainError], int] = {
    OrderNotFound: status.HTTP_404_NOT_FOUND,
    OrderAlreadyClosed: status.HTTP_409_CONFLICT,
    BusinessRuleViolation: status.HTTP_422_UNPROCESSABLE_ENTITY,
}

def register_exception_handlers(app: FastAPI) -> None:
    @app.exception_handler(DomainError)
    async def _domain_error(request: Request, exc: DomainError) -> JSONResponse:
        code = next((c for t, c in _STATUS.items() if isinstance(exc, t)), 400)
        return JSONResponse(status_code=code, content={"detail": str(exc), "code": type(exc).__name__})
```

- `HTTPException` only for pure HTTP concerns inside the API layer (auth, 404 on
  a path lookup done in the route) — never raised from `core/`.
- Unhandled exceptions → 500 with no stack trace in the body; they are logged.
- Request validation errors are FastAPI's 422 — don't reimplement them.

## sync vs async

- `async def` route **only if everything it awaits is async** (httpx.AsyncClient,
  asyncpg…). A blocking call (google-cloud SDKs, `requests`, pandas, SQLAlchemy
  sync) inside `async def` blocks the event loop.
- Otherwise plain `def`: FastAPI runs it in a threadpool. Most of our GCP SDK-based
  APIs are therefore `def` routes.
- CPU-heavy work does not belong in a request: offload to a Cloud Run Job / queue.

## Operational

- `GET /health` (liveness, no dependencies) — and `/ready` if it must check deps.
- Run: `uv run fastapi dev src/<package>/api/app.py` locally;
  in the container `uvicorn <package>.api.app:app --host 0.0.0.0 --port ${PORT:-8080}`
  (Cloud Run provides `PORT`).
- Structured (JSON) logs to stdout; no `print`.
- CORS only if a browser calls the API, origins from settings — never `"*"` with
  credentials.

## Testing

```python
@pytest.fixture
def client(settings: Settings, fake_repo: FakeOrderRepository) -> Iterator[TestClient]:
    app = create_app(lifespan=None)          # no real GCP clients in unit tests
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_repo] = lambda: fake_repo
    app.dependency_overrides[get_today] = lambda: date(2026, 1, 15)
    with TestClient(app) as c:
        yield c

def test_given_unknown_order_when_get_order_then_404(client: TestClient) -> None:
    response = client.get("/v1/orders/ord_000000000000")
    assert response.status_code == 404
```

- Business rules are tested on the **core functions** directly (fast, no HTTP);
  API tests cover routing, status codes, (de)serialisation, error mapping.
- Fakes over mocks: an in-memory class satisfying the `Protocol`.
- `create_app(lifespan=None)` keeps real clients out of unit tests; every
  dependency that would use them is overridden.
- Test naming: the `unit-test-given-when-then` skill.

## Review checklist

- [ ] `create_app()` factory + `lifespan`; no `on_event`, no client globals
- [ ] One `APIRouter` per resource, versioned prefix
- [ ] Routes thin; no business logic, no SQL in routes; domain/core has no FastAPI import
- [ ] Separate In/Out schemas; return annotations set; `extra="forbid"` on inputs
- [ ] `Annotated[..., Depends()]` aliases; everything overridable in tests
- [ ] Domain exceptions mapped centrally; no `HTTPException` in core
- [ ] `async def` only with fully async I/O
- [ ] `/health` endpoint; port from `PORT`
