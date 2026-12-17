---
name: python-typer-cli
description: Conventions for building command-line tools in Python with Typer — one Typer app with sub-apps per command group, Annotated options and arguments, typed parameters (Enum/Literal choices, Path with exists checks), thin commands that delegate to pure functions, settings resolved in the callback, domain errors mapped to exit codes, stdout for data vs stderr for messages, [project.scripts] entrypoint, and CliRunner tests. Trigger when creating a CLI, a command-line entrypoint or an admin/maintenance script in Python, adding a command or option, replacing argparse/click code, or reviewing Typer code. For HTTP APIs use python-fastapi-api.
---

# Typer CLIs

## Context

All our Python command-line tools use **Typer** (no `argparse`, no raw `click`,
no `sys.argv` parsing). Like an API route, a command is the **shell**: parse
options → call business code → print / exit. Logic lives in pure functions
(the `python-functional-style` skill); typing per
the `python-typing-models` skill; env config per
the `python-pydantic-settings` skill.

```bash
uv add typer        # includes rich + shellingham
```

## Where this layer lives

The package layout comes from the `python-hexagonal-flat` skill: `cli.py` is a
thin entrypoint over `Services` (built lazily by `wiring.py`, the only place
adapters are created); `core/` never imports `typer`. This skill covers the
Typer layer itself. When the CLI grows command groups, `cli.py` becomes a
`cli/` package with one module per group (`cli/orders.py`, `cli/users.py`).

```toml
# pyproject.toml
[project.scripts]
mytool = "<package>.cli:run"     # `run` wraps `app` to map domain errors (see below)
```

→ `uv run mytool orders export --since 2026-01-01`.

## The app

```python
# cli/__init__.py
import typer

from <package>.cli import orders, users
from <package>.wiring import Services, gcp_services

app = typer.Typer(
    name="mytool",
    help="Operate the orders platform.",
    no_args_is_help=True,
    pretty_exceptions_show_locals=False,   # never dump locals (secrets) on crash
)
app.add_typer(orders.app, name="orders")
app.add_typer(users.app, name="users")


def services() -> Services:   # monkeypatched in tests
    return gcp_services(get_settings())


@app.callback()
def main(
    ctx: typer.Context,
    verbose: Annotated[bool, typer.Option("--verbose", "-v", help="Debug logs.")] = False,
) -> None:
    """Global options; builds the services once for every command."""
    configure_logging("DEBUG" if verbose else get_settings().log_level)
    ctx.obj = services()      # lazy: no SDK imported until an operation runs
```

## Commands are thin

```python
# cli/orders.py
from datetime import datetime
from enum import StrEnum
from pathlib import Path
from typing import Annotated

import typer

app = typer.Typer(no_args_is_help=True, help="Order operations.")


class OutputFormat(StrEnum):
    JSON = "json"
    CSV = "csv"


@app.command()
def export(
    ctx: typer.Context,
    since: Annotated[datetime, typer.Option(formats=["%Y-%m-%d"], help="Start date.")],
    output: Annotated[Path, typer.Option("--output", "-o", dir_okay=False, writable=True)] = Path("orders.json"),
    fmt: Annotated[OutputFormat, typer.Option("--format", case_sensitive=False)] = OutputFormat.JSON,
    dry_run: Annotated[bool, typer.Option(help="Compute, don't write.")] = False,
) -> None:
    """Export orders created since a date."""
    svc: Services = ctx.obj
    orders = svc.orders_since(since.date())   # one Services operation
    content = render(orders, fmt=fmt)         # rendering is entrypoint code
    if dry_run:
        typer.echo(f"{len(orders)} orders would be written to {output}", err=True)
        raise typer.Exit()
    output.write_text(content)
    typer.echo(f"wrote {len(orders)} orders to {output}", err=True)
```

Rules:

- **`Annotated[T, typer.Option(...)]` / `typer.Argument(...)`** always — never the
  old `= typer.Option(default, ...)` style.
- **Arguments** = the thing the command acts on (positional, required); **options**
  = how (`--format`, `--dry-run`). Required options are fine, but prefer an
  argument for the main input.
- **Typed choices**: `StrEnum` (shown in `--help`, validated) or `Literal[...]`;
  never a free `str` checked by hand.
- **Paths are `Path`** with `exists=True`, `file_okay` / `dir_okay`,
  `readable` / `writable`, `resolve_path=True` as relevant — Typer validates them.
- Value constraints at the option: `min=`, `max=`, `formats=` for datetimes. For
  richer validation, parse into a Pydantic model in the command (one line) and
  let the error surface.
- Every command and option has a `help`; the command docstring is its help text.
- Destructive commands: `--dry-run` and/or `typer.confirm(..., abort=True)`
  (with a `--yes` option to skip it in CI).
- Command body: parse → call one `Services` operation → render. No business
  logic, no SQL, no adapter construction.

## Output & exit codes

- **stdout = data** (JSON, CSV, ids) — pipeable; **stderr = human messages**
  (`typer.echo(..., err=True)`, logs, progress). A CLI that pipes into `jq` must
  not print banners on stdout.
- Machine output via `--format json`; use `rich` tables only for the human format.
- Exit codes: `0` success, `1` business/runtime failure, `2` usage error (Typer's
  default for bad options). Exit with `raise typer.Exit(code=1)` — never
  `sys.exit` deep in the code, never from `core/`.
- Domain exceptions are mapped **once**, not caught in every command:

```python
def run() -> None:          # [project.scripts] mytool = "<package>.cli:run"
    try:
        app()
    except DomainError as exc:
        typer.echo(f"error: {exc}", err=True)
        raise SystemExit(1) from exc
```

## Settings vs options

- Environment-level config (project ids, URLs, secrets) → `Settings`, loaded in
  the entrypoint and passed to `wiring.py`.
- Per-invocation choices → options. An option may override a setting
  explicitly: `timeout or settings.request_timeout_s`.
- Options may read an env var (`typer.Option(envvar="MYTOOL_TOKEN")`) for a
  one-off; if several do, that's a `Settings` class.
- Secrets never as plain CLI options (they land in shell history): env var /
  Secret Manager via settings.

## Testing

```python
from typer.testing import CliRunner

runner = CliRunner()

def test_given_dry_run_when_export_then_no_file_written(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # Given
    out = tmp_path / "orders.json"
    monkeypatch.setattr(cli, "services", lambda: fake_services())   # Services on in-memory fakes
    # When
    result = runner.invoke(app, ["orders", "export", "--since", "2026-01-01", "-o", str(out), "--dry-run"])
    # Then
    assert result.exit_code == 0
    assert not out.exists()
```

- Business logic is tested on **core functions** directly; CLI tests cover parsing,
  exit codes and output wiring only.
- Swap the whole `Services` factory for one built on the fakes — never patch
  adapters deep inside the code.
- Naming per the `unit-test-given-when-then` skill.

## Review checklist

- [ ] Typer only; `Annotated` style for every parameter
- [ ] Sub-apps per command group; `no_args_is_help=True`
- [ ] Typed choices (`StrEnum`/`Literal`), `Path` with validation flags
- [ ] Commands thin; `core/` has no `typer` import
- [ ] Data → stdout, messages → stderr; meaningful exit codes; no `sys.exit` in core
- [ ] `Services` built once in the callback; no secrets as CLI options
- [ ] `[project.scripts]` entrypoint; `pretty_exceptions_show_locals=False`
- [ ] `CliRunner` tests for parsing and exit codes
