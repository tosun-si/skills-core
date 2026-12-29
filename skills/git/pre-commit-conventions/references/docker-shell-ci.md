# Dockerfile, shell, GitHub workflows and Cloud Build hooks

```yaml
  - repo: https://github.com/shellcheck-py/shellcheck-py
    rev: 8dc88d495a00d8777322d609d3bbeb32fe16bfda  # frozen: v0.12.0.1
    hooks:
      - id: shellcheck

  - repo: https://github.com/zizmorcore/zizmor-pre-commit
    rev: c7d31dc612dffdd4d3b2f2b88b9660d3ab057ee8  # frozen: v1.33.1
    hooks:
      - id: zizmor
        # A GH_TOKEN in the environment switches zizmor online.
        args:
          - --offline

  - repo: https://github.com/python-jsonschema/check-jsonschema
    rev: 5cd68003238a7d47422b94d96a5fa492667cc92c  # frozen: 0.40.0
    hooks:
      - id: check-github-workflows
      - id: check-dependabot
      - id: check-cloudbuild

  - repo: https://github.com/groupbees/pre-commit-hooks
    rev: e640c6cc48bc39e8b7adead49fa517fd29a59bcc  # frozen: v0.2.0
    hooks:
      - id: mise-docker-sync

  - repo: local
    hooks:
      - id: hadolint
        name: hadolint
        entry: hadolint
        language: system
        types:
          - dockerfile
      - id: actionlint
        name: actionlint
        entry: actionlint
        language: system
        files: ^\.github/workflows/[^/]+\.ya?ml$
```

- **shellcheck-py** ships the shellcheck binary in a Python wheel: a native
  hook, no Docker, nothing to install. The official
  `koalaman/shellcheck-precommit` hook is Docker-only.
- **zizmor** (workflow security: unpinned actions, template injection,
  over-broad permissions) through its Python wheel.
- **hadolint and actionlint as local hooks** on the binaries `mise.toml` pins:
  their upstream hooks are either Docker (`hadolint-docker`) or need a Go
  toolchain to build (`actionlint`).
- **mise-docker-sync** fails when a `FROM` or `COPY --from` image
  (python, uv, eclipse-temurin, node, golang, rust, hashicorp/terraform, the
  JDK of a maven image) disagrees with the nearest `mise.toml`, compared on
  the version parts both give (`python:3.13-slim` matches `3.13.11`).
  Dependabot bumps the Dockerfile but not `mise.toml`: its PR fails until both
  move. In the same `groupbees/pre-commit-hooks` entry as the other shared
  hooks when the repo already lists it.
- **check-jsonschema** validates workflows, `dependabot.yml` and
  `cloudbuild.yaml` against their schemas; keep only the ids whose files the
  repo has.
- A `# hadolint ignore=DL3008` or `# shellcheck disable=SC2086` is an
  exception the user approves, with the reason on the line above.
