---
name: mise-conventions
description: Conventions for mise (mise.toml) as the one place that pins a project's dev tools and toolchains (Python, uv, Java, Node, Terraform, Terragrunt, linters), locks them with checksums (mise.lock), loads the non-secret dev environment ([env]) and holds the project commands ([tasks]). Covers when to pick mise and when direnv stays the better fit, the uv venv auto-activation, secrets in mise.local.toml, mise in GitHub Actions (jdx/mise-action) and in agent shells (mise exec). Trigger when creating or editing mise.toml, mise.lock or mise.local.toml, replacing .python-version, .nvmrc, .terraform-version or .tool-versions, pinning a dev tool for contributors and CI, adding a project task, or choosing between mise and direnv. For direnv itself, see direnv-local-env.
---

# Dev tools, environment and tasks with mise

`mise.toml` says **which tools, at which exact version**, plus the dev
environment and the project commands. `mise install` from a fresh clone gives
every contributor, CI job and coding agent the same binaries, checked against
`mise.lock`.

## mise or direnv

Both load an environment when you enter the directory; pick **one** per repo.

| Pick | When |
|---|---|
| **mise** (default for new projects) | The project needs pinned tools: a Python/uv, Java, Node or Terraform/Terragrunt version, CLI linters. One file pins them, CI installs them with the same lock, and `[tasks]` gives `mise run lint` everywhere. |
| **direnv** (`direnv-local-env`) | Environment only, no tool to pin, or the `.envrc` needs real shell logic (computed values, `gcloud` lookups, `source_up` chains). Also an existing direnv repo that works: no migration without a reason. |

Never both loading variables in the same repo: two loaders, two answers to
"where does this variable come from".

## `mise.toml`

At the repository root, named `mise.toml`, committed. Start from
[`assets/mise.toml`](assets/mise.toml).

```toml
min_version = "2026.12.20"

[tools]
python = "3.13.11"
uv = "0.14.0"
pre-commit = "4.7.0"

[settings]
lockfile = true
disable_backends = ["asdf", "vfox"]
python.uv_venv_auto = true

[env]
UV_PYTHON_PREFERENCE = "only-system"
LOG_LEVEL = "debug"
_.file = { path = ".env", redact = true }

[tasks.lint]
description = "Run every pre-commit hook on the repository"
run = "pre-commit run --all-files --show-diff-on-failure"
```

- **Exact versions, looked up when written** (`mise latest <tool>`), never
  `"3"` or `"latest"`: a fuzzy version changes under people's feet and the
  bump is invisible in review.
- **Registry short names** (`uv`, `ruff`, `terraform`, `hadolint`): the
  registry maps each one to a backend that checks what it downloads (aqua,
  `github:`). Write a backend only for a tool the registry lacks
  (`github:<owner>/<repo>`, `pypi:<name>`).
- **`disable_backends = ["asdf", "vfox"]`**: those backends run third-party
  shell plugins on install; this turns the silent fallback into an error.
- **`min_version`** set to a mise release **at least a few days old**, so an
  older mise fails clearly instead of misreading the file. Never the release
  of the day: `jdx/mise-action` installs the newest release at least 24 hours
  old, and a newer `min_version` fails every CI job before any tool installs.
- **`lockfile = true`**: without it, no `mise.lock` is written.
- **Every binary a hook, a task or a CI job shells out to is listed.** A tool
  missing here is a prerequisite someone discovers as `command not found`.
- After editing `[tools]`: `mise fmt`, then `mise install` (which updates
  `mise.lock`).

### One pin per tool

`mise.toml` replaces `.python-version`, `.nvmrc`, `.node-version`,
`.terraform-version`, `.tool-versions`: move the version in and delete the old
file in the same change, or the two drift.

Three pins deliberately stay outside mise:

- **Libraries and tools the language lockfile already pins**: ruff and mypy in
  the `dev` group of `uv.lock`, Spotless in `pom.xml`. The editor, the hook
  and CI then run the same version (`pre-commit-conventions`).
- **Maven**: the wrapper (`mvnw`, `.mvn/wrapper/`) pins it; mise pins only the
  JDK.
- **Container images**: a `Dockerfile` `FROM python:3.13-slim` is read by no
  one but Docker. Keep its tag on the version `mise.toml` pins and bump both
  in the same PR; the `mise-docker-sync` hook of `pre-commit-conventions`
  fails the commit, and the Dependabot PR, while they disagree. Do not install
  mise in the image: use the official image of the tool.

### Stack notes

Read the matching reference when the repo has that stack:

- [`references/python-uv.md`](references/python-uv.md): mise installs Python
  and uv, uv the dependencies; venv auto-activation; monorepo layout.
- [`references/jvm.md`](references/jvm.md): JDK distribution and version,
  `JAVA_HOME`, Maven wrapper.
- [`references/terraform-gcp.md`](references/terraform-gcp.md): Terraform,
  Terragrunt, tflint, and the GCP variables (`CLOUDSDK_*`, impersonation).

## `[env]`: non-secret defaults only

A log level, a local URL, a GCP project id, `_.path = ["bin"]` for project
scripts. Values every contributor shares, committed.

**Secrets never go in `mise.toml`.** They go in `mise.local.toml` (personal
overrides, same format) or a `.env` loaded with `_.file`, both gitignored,
with a committed `.env.example` listing the names only. `redact = true` keeps
the values out of mise's output.

## `[tasks]`: the commands people, CI and agents run

`setup`, `lint`, `test`, `fmt` as mise tasks: `mise run test` locally, in CI
and from an agent is the same command. No Makefile or Taskfile beside them:
one task runner.

```toml
[tasks.setup]
description = "Install the project dependencies and the git hooks"
run = ["uv sync", "pre-commit install"]

[tasks.test]
description = "Run the test suite"
run = "uv run pytest"
```

A repo that already has a working Makefile or Taskfile keeps it until a
migration is asked for; then the migration replaces it in the same change.

## Trust and activation

- `mise trust` once after cloning: mise refuses a project's `[env]` and
  tasks until then. CI is trusted automatically (`CI` is set). Never trust a
  parent directory of every checkout to silence the prompt.
- Interactive shells: `eval "$(mise activate zsh)"` in `~/.zshrc`.
- **Coding agents and scripts run non-interactive shells**, where the prompt
  hook that activation relies on never fires. Have them run
  `mise exec -- <cmd>` or `mise run <task>`, never assume the tools are on
  `PATH`. Write that in the project's `AGENTS.md`.

## `.gitignore`

```gitignore
mise.local.toml
mise.local.lock
.env
```

`mise.lock` itself is committed.

## CI (GitHub Actions)

```yaml
      - uses: jdx/mise-action@<sha>  # v5.8.0
      - run: mise run lint
```

- With `mise.lock` committed, the action installs with `--locked`: anything
  the lock does not record fails.
- Never a `setup-python`, `setup-java`, `setup-node` or
  `hashicorp/setup-terraform` beside it: a second pin of the same tool.
- A job that needs only some tools installs only those
  (`install_args: uv python`), so it neither waits for nor fails on the rest.
- On Cloud Build or another runner, use the image
  `jdxcode/mise:<mise version>-debian` (Docker Hub), then
  `mise install --locked` and `mise exec -- <cmd>`.

## Updating versions

Dependabot does not read `mise.toml` (it does read `.pre-commit-config.yaml`,
`uv.lock` and `pom.xml`). So either:

- keep `mise.toml` short (toolchains and a few CLIs), and bump it by hand
  with `mise outdated` then `mise upgrade --bump`, which also updates
  `mise.lock`; or
- use Renovate, whose `mise` manager bumps `mise.toml` and `mise.lock`.

## CONTRIBUTING / README

Setup is: install mise (link its install page), `mise trust`, `mise install`,
`mise run setup`. The tool list is a link to `mise.toml`, never a copy of it.
