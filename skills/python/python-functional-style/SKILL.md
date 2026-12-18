---
name: python-functional-style
description: Functional programming style for Python code using only the standard library (no toolz, returns, fn.py) — pure functions, immutable data (frozen dataclasses, tuples, frozenset, Mapping), expressions over statements, comprehensions, functools/itertools/operator, structural pattern matching, side effects pushed to the edges, and separation of concerns via functional core / imperative shell when the code justifies it. Trigger when writing, refactoring or reviewing Python business logic or data transformations, when a function mutates its inputs or mixes I/O with logic, or when asked for FP-style, cleaner or more testable Python. For typing and data models see python-typing-models.
---

# Python functional style (stdlib only)

## Context

We write Python in a **functional style without adding a dependency**. Python is
not Haskell: the goal is not point-free code or monads, it is **code that is easy
to reason about and to test** — pure functions, immutable data, effects at the
edges. Everything here is plain stdlib (`dataclasses`, `functools`, `itertools`,
`operator`, `collections.abc`, `typing`).

Do **not** add `toolz`, `returns`, `fn.py`, `pyrsistent`, `pymonad`, etc. If a
construct needs a library to be readable in Python, write the plain version.

Typing rules (dataclass vs Pydantic, `mypy --strict`) live in
the `python-typing-models` skill; this skill assumes them.

## Rules

### 1. Pure functions by default

A function computes its result **only from its arguments** and does nothing else:
no I/O, no global state, no mutation of its inputs, no `datetime.now()` /
`uuid4()` / `random` hidden inside.

```python
# ❌ impure: reads the clock, mutates its input, logs
def apply_discount(order: dict) -> None:
    if datetime.now().month == 12:
        order["total"] *= 0.9
    logger.info("discount applied")

# ✅ pure: everything it depends on is a parameter, it returns a new value
def apply_discount(order: Order, *, today: date) -> Order:
    if today.month != 12:
        return order
    return replace(order, total=order.total * Decimal("0.9"))
```

Non-deterministic values (`now`, ids, random) are **passed in** — the caller (the
shell) produces them. Tests then need no `freezegun` / mocks.

### 2. Immutable data

| Need | Use | Not |
|------|-----|-----|
| Record / value object | `@dataclass(frozen=True, slots=True)` | mutable `@dataclass`, `dict` |
| Sequence returned by a function | `tuple[T, ...]` | `list[T]` (mutable) |
| Set | `frozenset[T]` | `set[T]` |
| Read-only mapping parameter | `Mapping[K, V]` (`collections.abc`) | `dict[K, V]` |
| Read-only sequence parameter | `Sequence[T]` / `Iterable[T]` | `list[T]` |
| Constant | `Final` | bare module variable |
| "Modify" a record | `dataclasses.replace(obj, field=new)` | `obj.field = new` |
| Validated immutable model | Pydantic `model_config = ConfigDict(frozen=True)` + `model_copy(update=...)` | — |

Accept the **widest** read-only type (`Iterable`, `Sequence`, `Mapping`), return
the **narrowest** concrete immutable one (`tuple`, `frozenset`, frozen dataclass).

A local list built inside a function and returned is fine — **local mutation is
not a sin** as long as it does not escape or touch an argument. Prefer a
comprehension anyway when it reads as well.

### 3. Expressions over statements

- **Comprehensions** over `for` + `append`; **generator expressions** when the
  result is consumed once (`sum(x.amount for x in lines)`).
- `map` / `filter` only when passing an **existing named function**
  (`map(str.strip, lines)`); with a lambda, write a comprehension.
- Conditional expression for a simple choice: `label = "ok" if valid else "ko"`.
- Early `return` over nested `if/else`.
- `match` (structural pattern matching, 3.10+) to branch on the **shape** of data
  instead of `isinstance` chains:

```python
def describe(event: Created | Updated | Deleted) -> str:
    match event:
        case Created(id=id_):
            return f"created {id_}"
        case Updated(id=id_, fields=fields) if fields:
            return f"updated {id_}: {', '.join(fields)}"
        case Updated(id=id_):
            return f"touched {id_}"
        case Deleted(id=id_):
            return f"deleted {id_}"
        case _:
            assert_never(event)  # mypy proves the match is exhaustive
```

### 4. The stdlib toolbox

| Tool | Use for |
|------|---------|
| `functools.reduce` | folding a sequence into one value — only when `sum`/`min`/`max`/`any`/`all`/`"".join` don't already do it |
| `functools.partial` | fixing arguments to build a specialised function |
| `functools.cache` / `lru_cache` | memoising a **pure** function (never one with side effects) |
| `functools.singledispatch` | open polymorphism on the type of the first argument |
| `itertools.groupby` | grouping **sorted** data (sort by the same key first) |
| `itertools.chain.from_iterable` | flattening |
| `itertools.batched` (3.12+) / `pairwise` / `accumulate` / `islice` | chunks, sliding pairs, running totals, lazy slicing |
| `operator.attrgetter` / `itemgetter` | sort / group keys instead of lambdas |

```python
from itertools import groupby
from operator import attrgetter

def total_by_customer(orders: Iterable[Order]) -> Mapping[str, Decimal]:
    key = attrgetter("customer_id")
    return {
        customer: sum((o.total for o in group), Decimal(0))
        for customer, group in groupby(sorted(orders, key=key), key=key)
    }
```

### 5. Composition: pipelines of small functions

Build a transformation as a **sequence of small named pure functions**, each
typed, each testable alone. Plain sequential calls are the most readable pipe in
Python:

```python
def normalise(rows: Iterable[RawRow]) -> tuple[Row, ...]:
    parsed = (parse_row(r) for r in rows)
    valid = (r for r in parsed if is_valid(r))
    return tuple(enrich(r) for r in valid)
```

Only when the steps are **data** (configurable list of transforms) write a
`compose`/`pipe` helper — a 3-line `reduce`, not a library:

```python
def pipe[T](value: T, *steps: Callable[[T], T]) -> T:   # PEP 695, 3.12+
    return reduce(lambda acc, step: step(acc), steps, value)
```

(On 3.11, declare `T = TypeVar("T")` instead of the `[T]` syntax.)

Functions are values: pass strategies as `Callable[[A], B]` parameters instead of
subclassing; return closures instead of building stateful classes.

### 6. Errors

- **Exceptions stay the error channel** — idiomatic Python, and what FastAPI /
  Typer / Pydantic expect. No home-made `Result`/`Either` monad.
- Raise **domain exceptions** (`class OrderNotFound(Exception)`) from the core,
  translate them at the edge (HTTP status, CLI exit code).
- When "absent" is a normal outcome, return `T | None`, not an exception.
- When a function legitimately produces either a value or a business rejection
  that the caller must handle, return a **union of frozen dataclasses**
  (`Accepted | Rejected`) and `match` on it — typed, exhaustive, no library.
- Never `except Exception: pass`; never use exceptions for ordinary control flow.

### 7. Classes — when, and what kind

Classes are fine for **data** (frozen dataclass, Pydantic model) and for
**adapters with a lifetime** (a DB client, an HTTP session). Avoid classes that
are just a bag of functions sharing mutable `self` state — write module-level
functions taking explicit parameters. No inheritance hierarchies for behaviour:
use `Protocol` + composition, or `singledispatch`.

## Separation of concerns — functional core, imperative shell

Apply it **when the code justifies it**, not by default on a 50-line script.
Signals that it does: logic is hard to test without mocks, the same rules are
called from an API *and* a CLI/job, a function both fetches and decides, a file
mixes SQL/HTTP calls with business rules.

- **Core**: pure functions + immutable models. No I/O imports (`requests`,
  `google.cloud`, `sqlalchemy`, `os.environ`, `open`, logging of business events).
  100 % unit-testable with plain values.
- **Shell**: reads inputs (settings, DB, HTTP, files), calls the core, writes
  outputs. Thin, little logic, covered by a few integration tests.
- **Entry points** (FastAPI router, Typer command, Cloud Run `main`) are part of
  the shell: parse → call → render. See
  the `python-fastapi-api` skill and
  the `python-typer-cli` skill.

**Where files live is not this skill's call**: a script or a small module just
keeps pure functions apart from the few that do I/O; as soon as there is a
package to structure, follow the `python-hexagonal-flat` skill (CLIs, SDKs, MCP
servers, tool cores: `core/`, `ports.py`, `service.py`, `adapters/`, `wiring.py`)
or the `python-hexagonal-clean-archi` skill (HTTP services with a database:
domain / application / infrastructure). Both are this pattern at scale.

Dependencies point **inward**: adapters and entry points import the core; the
core imports nothing from them. When the core needs something external, it receives
the **data** (preferred) or a `Protocol`-typed callable/object as a parameter:

```python
class OrderRepository(Protocol):
    def get(self, order_id: str) -> Order | None: ...

def close_order(order_id: str, *, repo: OrderRepository, today: date) -> Order:
    order = repo.get(order_id)
    if order is None:
        raise OrderNotFound(order_id)
    return close(order, today=today)   # `close` is pure core
```

## Review checklist

- [ ] Business functions are pure; `now`/ids/random/settings are parameters
- [ ] No argument is mutated; "updates" use `replace` / `model_copy(update=...)`
- [ ] Records are frozen dataclasses (or frozen Pydantic models at boundaries)
- [ ] Parameters typed `Iterable`/`Sequence`/`Mapping`; returns `tuple`/`frozenset`/frozen
- [ ] Comprehensions instead of `for`+`append`; no `map(lambda …)`
- [ ] `match` + `assert_never` for closed unions
- [ ] I/O lives in adapters/entry points, not in core modules
- [ ] No FP library added to `pyproject.toml`
