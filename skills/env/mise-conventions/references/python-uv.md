# Python + uv with mise

mise installs the interpreter and uv; uv installs the dependencies from
`uv.lock` into `.venv`. Two settings make uv and the shell agree on that.

```toml
[tools]
python = "3.13.11"
uv = "0.14.0"

[settings]
python.uv_venv_auto = true

[env]
UV_PYTHON_PREFERENCE = "only-system"
```

- **`UV_PYTHON_PREFERENCE = "only-system"`**: uv takes the Python on `PATH`,
  which is mise's, and never one it downloaded itself. Without it, a machine
  that already holds a uv-managed 3.13 can build the venv on that one.
- **`python.uv_venv_auto = true`**: mise activates the `.venv` of the uv
  project you are in (`VIRTUAL_ENV`, `.venv/bin` first on `PATH`), so
  `pytest`, `ruff` and `python` resolve without `uv run` or `source`. It
  activates an existing `.venv`: `mise run setup` (`uv sync`) creates it.
- **`requires-python` in `pyproject.toml`** stays: it is the range the package
  supports, not the pin. The pin is `mise.toml`. No `.python-version`.
- **ruff and mypy are dev dependencies** (`uv add --dev ruff mypy`), pinned by
  `uv.lock`, not by mise (`python-typing-models`, `pre-commit-conventions`).

## Monorepo: Python project in a subfolder

`uv_venv_auto` activates `api/.venv` only while you are inside `api/`. To have
it active from the repository root too (a root `mise run test` that calls
`pytest`), point at it explicitly instead:

```toml
[env]
UV_PYTHON_PREFERENCE = "only-system"
_.python.venv = { path = "api/.venv" }
```

Use one or the other, not both. With several Python projects, keep
`uv_venv_auto`: each project's venv is active inside its own folder.

## Coming from `python-uv-direnv`

| direnv | mise |
|---|---|
| `.envrc` `uv venv` + `VIRTUAL_ENV` + `PATH_add .venv/bin` | `python.uv_venv_auto = true` |
| `.python-version` read by uv | `python = "<version>"` in `[tools]` |
| `.envrc.local` secrets | `mise.local.toml` or `.env` via `_.file` |
| `direnv allow` | `mise trust` |

Delete `.envrc` and `.envrc.example` in the same change, or two loaders set
the same variables.
