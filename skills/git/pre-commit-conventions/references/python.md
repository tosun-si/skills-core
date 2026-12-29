# Python (uv) hooks

ruff and mypy are dev dependencies pinned by `uv.lock`
(`uv add --dev ruff mypy`), so the hook, the editor (`ruff` extension with
`importStrategy: fromEnvironment`, mypy from `.venv`) and CI run one version,
and Dependabot's `uv` ecosystem bumps them.

```yaml
  - repo: https://github.com/groupbees/pre-commit-hooks
    rev: e640c6cc48bc39e8b7adead49fa517fd29a59bcc  # frozen: v0.2.0
    hooks:
      - id: uv-ruff-check
      - id: uv-ruff-format
      - id: uv-mypy
```

The shared hooks of
[groupbees/pre-commit-hooks](https://github.com/groupbees/pre-commit-hooks)
run `uv run --frozen ruff check --fix --force-exclude`, `ruff format
--force-exclude` and `mypy` (no file names): the project only lists the ids.
Outside GroupBees, or to change a hook for one project only, the same hooks
inline:

<details>
<summary>Equivalent <code>repo: local</code> hooks</summary>

```yaml
  - repo: local
    hooks:
      - id: ruff-check
        name: ruff check
        entry: uv run --frozen ruff check --fix --force-exclude
        language: system
        types_or:
          - python
          - pyi
        require_serial: true
      - id: ruff-format
        name: ruff format
        entry: uv run --frozen ruff format --force-exclude
        language: system
        types_or:
          - python
          - pyi
        require_serial: true
      - id: mypy
        name: mypy
        entry: uv run --frozen mypy
        language: system
        types_or:
          - python
          - pyi
        pass_filenames: false
```

</details>

- **`uv run --frozen`**: runs from `uv.lock` without re-resolving it, so a
  hook never rewrites the lockfile.
- **`--force-exclude`**: pre-commit passes file names explicitly; without it,
  ruff checks files that `exclude` in `pyproject.toml` lists.
- **`check` before `format`**: a lint fix can change formatting, never the
  reverse.
- **mypy with `pass_filenames: false`** checks the paths of
  `[tool.mypy] files` in `pyproject.toml`: given single files, mypy loses the
  rest of the program and reports false errors (or misses real ones). Its
  config is in `python-typing-models`.
- Not the `astral-sh/ruff-pre-commit` or `mirrors-mypy` hooks: they install
  a second ruff, and mypy without the project's dependencies, so every
  third-party import becomes `Any`.
- The tests stay in CI: `uv run pytest`.
