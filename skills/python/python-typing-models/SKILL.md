---
name: python-typing-models
description: Typing conventions for Python code — full type hints checked by mypy --strict (with the pydantic plugin), and the decision rule between stdlib dataclasses (internal, trusted data) and Pydantic v2 models (untrusted data at the boundaries — API payloads, files, JSON, external services) with field/model validators for type and value constraints. Covers modern typing syntax, Protocol, Literal, NewType, Annotated constraints, TypedDict, and the mypy/ruff config for pyproject.toml. Trigger when writing or reviewing typed Python, defining a data model or DTO, choosing dataclass vs Pydantic, adding validation, or setting up mypy. For configuration and env vars see python-pydantic-settings.
---

# Python typing & data models

## Context

Every Python function, method and attribute is **typed**, and the types are
**checked** — annotations nobody checks drift and lie. We use:

- **stdlib `dataclasses`** for internal data we already trust,
- **Pydantic v2** where data enters the program and must be validated,
- **`pydantic-settings`** for configuration — see
  the `python-pydantic-settings` skill,
- **mypy `--strict`** in CI and pre-commit.

Immutability and purity rules are in
the `python-functional-style` skill.

## Do we need mypy? Yes.

Type hints without a checker are documentation that rots. Run **mypy in strict
mode** with the **pydantic plugin** (it understands `BaseModel.__init__`,
validators, `Field` defaults). Pyright is acceptable in the IDE, but **mypy is the
CI gate** so everyone checks against the same tool.

```toml
# pyproject.toml
[dependency-groups]
dev = ["mypy>=1.13", "ruff>=0.8"]   # + types-* stubs for untyped deps

[tool.mypy]
python_version = "3.12"
strict = true
plugins = ["pydantic.mypy"]
warn_unreachable = true
enable_error_code = ["ignore-without-code", "redundant-expr", "truthy-bool"]

[tool.pydantic-mypy]
init_forbid_extra = true
init_typed = true
warn_required_dynamic_aliases = true

# untyped third-party libs: scope the escape hatch, never globally
[[tool.mypy.overrides]]
module = ["some_untyped_lib.*"]
ignore_missing_imports = true

[tool.ruff.lint]
select = ["E", "F", "I", "UP", "B", "SIM", "ANN", "TC", "PL", "RUF"]
```

```bash
uv run mypy src tests
uv run ruff check . && uv run ruff format --check .
```

- `# type: ignore[code]` only **with the error code** and a short reason; never
  bare.
- `Any` is a last resort at an untyped boundary; narrow it immediately
  (validate with Pydantic, or `cast` with a comment explaining why it's true).
- Tests are type-checked too.

## Typing syntax (3.11+)

| Write | Not |
|-------|-----|
| `list[str]`, `dict[str, int]`, `tuple[int, ...]` | `List`, `Dict`, `Tuple` |
| `X \| None` | `Optional[X]` |
| `A \| B` | `Union[A, B]` |
| `from collections.abc import Iterable, Sequence, Mapping, Callable, Iterator` | same names from `typing` |
| `Self` for fluent/alternate constructors | `"ClassName"` |
| `type Alias = ...` (3.12) or `Alias: TypeAlias = ...` | bare assignment |

- **Parameters**: the widest abstract type you need (`Iterable`, `Mapping`).
  **Returns**: concrete (`tuple`, `dict`, frozen dataclass).
- **`Literal["dev", "qua", "prd"]`** or a `StrEnum` for closed sets of values —
  never a bare `str` the code then compares against strings.
- **`NewType`** for ids that must not be mixed: `CustomerId = NewType("CustomerId", str)`.
- **`Protocol`** for "anything with these methods" (injectable deps, callbacks) —
  structural, no inheritance needed. For ports, follow the project's architecture
  skill (`python-hexagonal-flat`: Protocols; `python-hexagonal-clean-archi`: ABCs).
- **`Final`** for constants; **`ClassVar`** for class-level attributes.
- **`TypedDict`** only to type a dict you don't own (a JSON shape from a lib,
  `**kwargs`); for your own data, use a dataclass.
- `from __future__ import annotations` is not needed on 3.12+; with Pydantic,
  avoid it in model modules unless you know the forward-ref implications.

## Dataclass or Pydantic — the decision rule

> **Validate at the boundary, trust inside.**

| Situation | Use |
|-----------|-----|
| Data from outside: HTTP request/response, JSON/YAML file, message, CSV row, external API, DB row you don't control | **Pydantic `BaseModel`** |
| Value constraints to enforce (ranges, regex, cross-field rules) on untrusted input | **Pydantic** |
| Need (de)serialisation: `model_validate_json`, `model_dump(mode="json")`, JSON schema | **Pydantic** |
| Internal domain record built by your own code from already-validated data | **`@dataclass(frozen=True, slots=True)`** |
| Hot path, many instances, no validation needed | **dataclass** |
| Configuration / env vars | **`pydantic-settings`** (other skill) |

Don't validate the same data twice: a Pydantic model at the edge can be mapped
to a domain dataclass (`Order(**dto.model_dump())` or an explicit `to_domain()`),
or used as is in small projects — pick one per project and stay consistent. Don't
put Pydantic in the core "just in case".

### Dataclass conventions

```python
from dataclasses import dataclass, field
from decimal import Decimal
from typing import NewType

OrderId = NewType("OrderId", str)

@dataclass(frozen=True, slots=True, kw_only=True)
class OrderLine:
    sku: str
    quantity: int
    unit_price: Decimal

    @property
    def total(self) -> Decimal:
        return self.unit_price * self.quantity

@dataclass(frozen=True, slots=True, kw_only=True)
class Order:
    id: OrderId
    lines: tuple[OrderLine, ...] = ()
    tags: frozenset[str] = field(default_factory=frozenset)

    def __post_init__(self) -> None:          # cheap invariants only
        if any(line.quantity <= 0 for line in self.lines):
            raise ValueError("quantity must be > 0")
```

- `frozen=True, slots=True` always; `kw_only=True` when > 2 fields.
- Never a mutable default: `field(default_factory=...)`.
- `__post_init__` for **invariants** only — no I/O, no coercion (that's Pydantic's job).

### Pydantic conventions (v2)

```python
from decimal import Decimal
from typing import Annotated, Literal, Self

from pydantic import (
    BaseModel, ConfigDict, Field, field_validator, model_validator,
    EmailStr, HttpUrl, PositiveInt, StringConstraints,
)

Sku = Annotated[str, StringConstraints(strip_whitespace=True, pattern=r"^[A-Z0-9-]{4,32}$")]

class OrderLineIn(BaseModel):
    model_config = ConfigDict(frozen=True, extra="forbid", str_strip_whitespace=True)

    sku: Sku
    quantity: PositiveInt
    unit_price: Annotated[Decimal, Field(gt=0, max_digits=12, decimal_places=2)]

class OrderIn(BaseModel):
    model_config = ConfigDict(frozen=True, extra="forbid")

    customer_email: EmailStr                      # needs pydantic[email]
    callback_url: HttpUrl | None = None
    lines: Annotated[tuple[OrderLineIn, ...], Field(min_length=1)]
    currency: Literal["EUR", "USD"] = "EUR"

    @field_validator("lines")
    @classmethod
    def _unique_skus(cls, lines: tuple[OrderLineIn, ...]) -> tuple[OrderLineIn, ...]:
        skus = [line.sku for line in lines]
        if len(skus) != len(set(skus)):
            raise ValueError("duplicate sku")
        return lines

    @model_validator(mode="after")
    def _max_amount(self) -> Self:
        if sum(line.unit_price * line.quantity for line in self.lines) > 100_000:
            raise ValueError("order exceeds 100k")
        return self
```

Rules:

- **Declarative constraints first** (`Field(gt=, le=, min_length=, pattern=)`,
  `Annotated` + `StringConstraints`, constrained types `PositiveInt`, `EmailStr`,
  `HttpUrl`, `AwareDatetime`), validators only for what they can't express.
- Reusable constrained types as module-level `Annotated` aliases (`Sku` above),
  shared across models.
- `@field_validator` for one field, `@model_validator(mode="after")` for
  cross-field rules (typed, returns `Self`). `mode="before"` only to reshape raw
  input. Validators are **pure**: no I/O, no DB lookups.
- Raise `ValueError` (or `PydanticCustomError`) inside validators — Pydantic
  turns it into a `ValidationError`.
- `extra="forbid"` on inputs (typos fail loudly); `frozen=True` unless the model
  really needs mutation.
- `strict=True` (per model or per field) when coercion (`"1"` → `1`) would hide
  bad upstream data.
- Parse with `Model.model_validate(obj)` / `model_validate_json(raw)`; serialise
  with `model_dump(mode="json")` / `model_dump_json()`. Never `.dict()`/`.json()`
  (v1 API).
- Validate a bare type (list of models, union) with `TypeAdapter(list[OrderIn])`
  — instantiate it once at module level.
- Derived read-only values: `@computed_field` + `@property`.
- Don't subclass models for "variants" of a payload deeply; prefer small models
  and composition. Discriminated unions:
  `Annotated[Card | Transfer, Field(discriminator="kind")]`.

Tests for these models follow
the `unit-test-given-when-then` skill
(parametrised valid/invalid cases, `pytest.raises(ValidationError)`).

## Review checklist

- [ ] Every def has parameter **and** return annotations (incl. `-> None`)
- [ ] `mypy --strict` with `pydantic.mypy` plugin passes in CI
- [ ] No bare `# type: ignore`, no unexplained `Any`/`cast`
- [ ] Untrusted input → Pydantic with `extra="forbid"`; internal data → frozen dataclass
- [ ] Constraints declared with `Field`/`Annotated` before writing validators
- [ ] Closed value sets are `Literal`/`StrEnum`, not `str`
- [ ] Pydantic v2 API only (`model_validate`, `model_dump`, `ConfigDict`)
