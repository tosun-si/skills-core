---
name: pre-commit-conventions
description: Conventions for pre-commit (.pre-commit-config.yaml) as the deterministic lint, format and check gate shared by people, CI and coding agents - the baseline hooks every repo gets, yamllint --strict, a commit-msg hook rejecting AI attribution, local hooks that run the version the project already pins (uv.lock, pom.xml, mise.toml) instead of a second copy, SHA-pinned upstream hooks bumped by Dependabot, no Docker hooks and no test suites in hooks, and how an agent reacts to a failing hook. Per-stack hooks for Python (ruff, mypy), Java (Spotless), Terraform/Terragrunt, Dockerfiles, shell and GitHub workflows. Trigger when creating or editing .pre-commit-config.yaml or .yamllint.yaml, adding or bumping a hook, wiring lint into CI, a hook fails during a commit, or setting up linting and formatting for a repo.
---

# pre-commit: one lint gate for people, CI and agents

The rules live in tool configuration (`pyproject.toml`, `pom.xml`,
`.yamllint.yaml`) and run through `.pre-commit-config.yaml`. This skill says
how to wire them; it never restates a linter's rules. A hook that fails stops
an agent every time; an instruction in a skill does not.

## Baseline: every repo

Copy [`assets/pre-commit-config.yaml`](assets/pre-commit-config.yaml) to
`.pre-commit-config.yaml` and [`assets/yamllint.yaml`](assets/yamllint.yaml)
to `.yamllint.yaml`, then add the hooks of each stack the repo holds:

| Repo holds | Read |
|---|---|
| Python (uv) | [`references/python.md`](references/python.md) |
| Java (Maven) | [`references/java.md`](references/java.md) |
| Terraform / Terragrunt | [`references/terraform.md`](references/terraform.md) |
| Dockerfile, shell scripts, GitHub workflows, Cloud Build | [`references/docker-shell-ci.md`](references/docker-shell-ci.md) |

The baseline holds:

- `pre-commit-hooks`: whitespace, end of file, LF line endings, YAML/TOML/JSON
  parse, large files (lockfiles excluded), merge markers, private keys,
  shebangs.
- **`yamllint --strict`**: without `--strict`, warnings print and the hook
  still passes. The asset config extends `default` and only relaxes what
  GitHub workflows need (`truthy` keys, one space before a pin comment,
  no line length).
- **`no-ai-attribution`** (`commit-msg`, from
  [groupbees/pre-commit-hooks](https://github.com/groupbees/pre-commit-hooks)):
  rejects a `Co-authored-by:` naming an AI tool and a
  `Generated with Claude/Copilot/…` line. A human co-author and "fixtures
  generated with protoc" pass.
  `default_install_hook_types: [pre-commit, commit-msg]` is what makes
  `pre-commit install` install it; without that key it never runs.
  `default_stages: [pre-commit, pre-push, manual]` keeps the file hooks
  out of the `commit-msg` run.

## Setting up a repo

pre-commit reads only the repo's own `.pre-commit-config.yaml`: there is no
`extends` and no remote config. Every repo carries its files, generated from
this skill's assets. In one change:

1. **`.pre-commit-config.yaml`** from the asset, plus the hooks of each stack
   the repo holds (table above); drop a baseline id whose files the repo
   cannot have. **`.yamllint.yaml`** from the asset. **`.tflint.hcl`** for
   Terraform.
2. **Pin pre-commit**: in `mise.toml` (`mise-conventions`), or in the `dev`
   group of a uv project. A `setup` task runs `pre-commit install`.
3. **Dependabot**: add the `pre-commit` ecosystem to `.github/dependabot.yml`
   (snippet below), beside the stack's own (`uv`, `maven`).
4. **CI**: a lint job, made a required check (below).
5. **First run**: `pre-commit run --all-files`, and commit the fixes in a
   separate commit (`Apply pre-commit fixers to the whole repository`), so the
   setup commit stays reviewable.
6. **`AGENTS.md`**: the three lines of [`references/agents.md`](references/agents.md);
   optionally the Claude Code post-edit hook (`.claude/settings.json` and
   `.claude/hooks/pre-commit-post-edit.sh`).
7. **README / CONTRIBUTING**: `pre-commit install` (or `mise run setup`) in
   the setup steps (`readme-manager`).

```yaml
# .github/workflows/ci.yml: the lint job
  lint:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@<sha>  # v7.0.1
        with:
          persist-credentials: false
      - uses: jdx/mise-action@<sha>  # v5.8.0
      - run: mise run lint
```

### Same hooks across many repos

Three Python repos have three near-identical `.pre-commit-config.yaml`: that
is expected. Each repo pins its own revisions, Dependabot bumps them one repo
at a time behind CI, and an old branch still runs the config it was written
with. What must not be copied is **logic**. When repos share custom hooks
(`no-ai-attribution`, a hook with long `entry`/`args`), move them to one hook
repository with a `.pre-commit-hooks.yaml` (a remote hook may be
`language: system`), and each repo lists only the ids, pinned by SHA like any
upstream hook. The tool versions stay in each project's lockfile. For
GroupBees that repository is
[groupbees/pre-commit-hooks](https://github.com/groupbees/pre-commit-hooks)
(`uv-ruff-check`, `uv-ruff-format`, `uv-mypy`, `no-ai-attribution`): add a
shared hook there, with its pass and fail cases, rather than as a
`repo: local` hook copied into several projects.

## Where a hook's tool comes from

**One version per tool.** If the editor runs ruff 0.17 and the hook ruff 0.15,
they rewrite the same lines back and forth.

1. **The project already pins the tool** (ruff and mypy in `uv.lock`, Spotless
   in `pom.xml`): a `repo: local` hook runs that pin (`uv run --frozen ruff`,
   `./mvnw spotless:apply`). Never an upstream mirror hook beside it.
2. **The tool is a CLI the repo pins in `mise.toml`** (hadolint, tflint,
   terraform): `repo: local`, `language: system`, calling the binary
   (`mise-conventions`).
3. **The tool exists only for the hook** (`pre-commit-hooks`, yamllint,
   shellcheck-py, zizmor, check-jsonschema): the upstream hook repo, pinned
   by SHA. Nothing else runs it, so there is no second version.

Local hooks always set `language: system` (or `pygrep` for a pure regex) and
either `types`/`files` or `pass_filenames: false`; an unfiltered local hook
runs on every file. Group them under one `- repo: local`.

## Pinning and updates

- **Every `rev` is a full commit SHA with `# frozen: <tag>`**, written by
  `pre-commit autoupdate --freeze`. A tag can be moved; a SHA cannot.
- **Dependabot bumps them**: it supports the `pre-commit` ecosystem and keeps
  the `# frozen:` comment in sync.

  ```yaml
  # .github/dependabot.yml
    - package-ecosystem: pre-commit
      directory: /
      schedule:
        interval: weekly
  ```
- Look a version up when writing it (`gh release view -R <owner>/<repo>`,
  then `gh api repos/<owner>/<repo>/commits/<tag> --jq .sha`), never from
  memory.

## What never goes in a hook

- **Docker hooks** (`language: docker`, `docker_image`): they need a daemon,
  are slow on macOS and break in CI runners without Docker. Most repos ship a
  native id beside the Docker one (`hadolint` vs `hadolint-docker`,
  `actionlint` vs `actionlint-docker`): pick the native one.
- **Test suites** (`pytest`, `mvn test`, `go test`): slow, not file-scoped,
  and they need services. A slow gate gets bypassed with `--no-verify`, which
  also skips the linters. Tests run in CI. Type checking (mypy) is static
  analysis and stays.
- **Network calls**: a hook must pass offline (`zizmor --offline`).

## CI runs the same gate

The lint job runs `pre-commit run --all-files --show-diff-on-failure` (or
`mise run lint`) on every PR and on push to `main`, never path-filtered, and
is the required check. It installs every binary a `language: system` hook
calls (mise, uv, the JDK), or the hook fails with `Executable not found`.
`commit-msg` hooks do not run with `--all-files`: they guard local commits.

## When a hook fails (people and agents)

- **A fixer changed files** (`end-of-file-fixer`, `ruff format`,
  `spotless:apply`): the commit was not created. Review the diff, `git add`
  the fixed files and commit again. Never `--amend` a commit that does not
  exist yet, and never amend a pushed one.
- **A checker failed** (yamllint, mypy, shellcheck): fix the cause in the code.
- **Never** `git commit --no-verify`, `SKIP=<id>`, a new `# noqa` /
  `# type: ignore` / `# hadolint ignore=` / `# shellcheck disable=`, or an
  `exclude:` added to get green. If an exception is genuinely needed, ask the
  user, and write the reason next to it.
- An agent runs `pre-commit run --files <changed files>` before committing, so
  the commit itself goes through first time. For the agent loop, see
  [`references/agents.md`](references/agents.md).

## Setup and traps

- `pre-commit install` once per clone (or in `mise run setup`). Re-run it when
  `default_install_hook_types` changes.
- **A global `core.hooksPath`** makes `pre-commit install` refuse. If that
  global hooks directory delegates to `.git/hooks/<hook>` (a dispatcher), install
  with the setting blanked for that one command, and the dispatcher then
  runs pre-commit:

  ```bash
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0= pre-commit install
  ```
- Pin `pre-commit` itself: in `mise.toml`, or in the `dev` group of a uv
  project (`uv run pre-commit`).
- `prek` (a Rust reimplementation) reads the same `.pre-commit-config.yaml`
  and is faster; the config stays valid with either runner.
- Block style only in `.pre-commit-config.yaml` (`args:` as a `-` list).
