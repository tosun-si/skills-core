---
name: readme-manager
description: Creates and keeps up to date the README.md of a project (service, job, data pipeline, CLI, library, infrastructure repo) - what goes in it, in which order, the CI badges line for GitHub or GitLab, and the copy-pasteable getting-started path. Trigger when scaffolding a project, creating or editing a README.md, or when a change alters how the project is installed, configured, run, tested or deployed (new environment variable, renamed command, new environment, new CI stage). Also used by generator skills to write the README of the project they scaffold. Skip for the design rationale (architecture-md-manager) and for the agent context (agents-md-manager).
---

# Skill: README Manager

## Context

A `README.md` answers exactly one question: **"I just landed here — what is this
and how do I run it?"** Anything that does not serve that question lives
elsewhere, and the README links to it:

| Content | Home | Owned by |
|---------|------|----------|
| What it is, how to install / configure / run / test / deploy it | `README.md` | this skill |
| Why it is built this way, components, data flow, constraints | `ARCHITECTURE.md` (only when the project needs one) | the `architecture-md-manager` skill |
| Durable context for coding agents (tracker, cloud projects, applied skills) | `AGENTS.md` | the `agents-md-manager` skill |
| Team conventions (naming, layout, CI, Dockerfile, pyproject) | the catalog skills | referenced by name, never copied |

**One home per fact.** Never restate a section of `ARCHITECTURE.md`, `AGENTS.md`
or a skill in the README — link to it.

## Modes

| Mode | Trigger | Behavior |
|------|---------|----------|
| `create` | No `README.md` at the project root | Render `assets/README.md.template`, drop the sections that do not apply |
| `update` | A `README.md` exists | Edit only the sections the change affects; keep the hand-written content; reorder to the structure below only when asked |

The project root is the repo root for a standalone repo, or the component folder
in a monorepo — each component of a monorepo gets its own README, scoped to it,
linking back to the root one.

## Structure (mandatory order)

Render `assets/README.md.template`. Every section is optional except the title,
the one-liner, Description and Getting started; **drop a section rather than
leaving it empty or with a placeholder**.

1. **Title** — `# <project-name>`, exactly the repo / folder name.
2. **Badges** — one line right under the title (see *Badges*), or none.
3. **One-liner** — one or two sentences: what it is and what it does.
4. **Description** — 3 to 10 lines. What it is in plain words, the problem it
   solves, what it is *not* when there is an obvious confusion, and the catalog
   pattern it instantiates in one line (`Flat hexagonal CLI — see the
   python-hexagonal-flat skill`). Ends with a link to `ARCHITECTURE.md` when it
   exists. No design rationale, no benchmark, no tech-stack justification.
5. **Getting started** — the core of the file (see below):
   Prerequisites · Installation · Configuration · Usage.
6. **Development** — run the tests and the linters. Only when the repo has no
   `CONTRIBUTING.md`; otherwise one line linking to it.
7. **Deployment** — how the project reaches each environment.
8. **Contributing** — one line linking `CONTRIBUTING.md`, only if the file exists.
9. **License** — only for a public project: one line naming the licence and
   linking the `LICENSE` file.

**Never pick a licence.** A private repo gets no License section. A public one
without a `LICENSE` file: ask the user which licence, never choose it for them.

## Badges

One line, under the title, linked — never a wall. Build the URLs from the remote
and the default branch, never by hand:

```bash
git remote get-url origin                           # host + <OWNER>/<REPO> (or <PROJECT_PATH>)
git symbolic-ref --short refs/remotes/origin/HEAD   # origin/<DEFAULT_BRANCH>
```

**GitHub** — one badge per workflow that gates the default branch, plus the
release:

```markdown
[![ci](https://github.com/<OWNER>/<REPO>/actions/workflows/<WORKFLOW_FILE>/badge.svg?branch=<DEFAULT_BRANCH>)](https://github.com/<OWNER>/<REPO>/actions/workflows/<WORKFLOW_FILE>) [![release](https://img.shields.io/github/v/release/<OWNER>/<REPO>)](https://github.com/<OWNER>/<REPO>/releases)
```

**GitLab** (gitlab.com or self-managed — take `<GITLAB_HOST>` from the remote):

```markdown
[![pipeline](https://<GITLAB_HOST>/<PROJECT_PATH>/badges/<DEFAULT_BRANCH>/pipeline.svg)](https://<GITLAB_HOST>/<PROJECT_PATH>/-/pipelines?ref=<DEFAULT_BRANCH>) [![coverage](https://<GITLAB_HOST>/<PROJECT_PATH>/badges/<DEFAULT_BRANCH>/coverage.svg)](https://<GITLAB_HOST>/<PROJECT_PATH>/-/pipelines?ref=<DEFAULT_BRANCH>) [![release](https://<GITLAB_HOST>/<PROJECT_PATH>/-/badges/release.svg)](https://<GITLAB_HOST>/<PROJECT_PATH>/-/releases)
```

| Badge | Add it only when |
|-------|------------------|
| CI / pipeline | a workflow or `.gitlab-ci.yml` runs on the default branch — always, in practice |
| coverage | a job publishes a coverage figure (GitLab `coverage:` regex or Cobertura report; on GitHub, a coverage service actually wired in CI); otherwise it shows `unknown` |
| release | the project cuts releases; otherwise it shows `none` |
| licence | public project with a `LICENSE` file (`https://img.shields.io/github/license/<OWNER>/<REPO>`) |

No other badge (language version, "made with", stars): they decorate, they do
not inform. On a private repo the badges render for logged-in viewers only —
expected, not a bug.

## Getting started

A newcomer copy-pastes their way from a fresh clone to a running project without
leaving this section.

- **One command per fenced block, tagged with its language** (`bash`), no `$`
  prompt, no interleaved output.
- **Target platform: Linux and macOS** (WSL on Windows), plus the CI. Prefer a
  distro-neutral, version-pinned install (`uv tool install`, the tool's own
  installer with an explicit version); when a system package is unavoidable,
  give the `apt` / `brew` line or link the tool's install page. Never invent a
  package name.
- **Prerequisites** — only what the steps below need, with versions that
  matter: `uv`, `direnv`, a cloud CLI with its credentials, the access needed
  to run it (name the group or role, link the access request if there is one).
- **Installation** — clone (URL from `git remote get-url origin`, never
  invented), then the setup commands. For a Python project: `direnv allow`,
  `uv sync` — the `.envrc` and index details belong to the `python-uv-direnv`
  skill: show the commands, not the mechanism.
- **Configuration** — a table of the settings the project reads, or the path of
  the per-environment config files (`config/<env>/…`) with one line on what they
  hold. Placeholders only — never a real secret, token or key.

  ```markdown
  | Variable | Required | Default | Description |
  |----------|----------|---------|-------------|
  | `PROJECT_ID` | yes | — | Cloud project the job writes to |
  | `LOG_LEVEL` | no | `INFO` | Logging level |
  ```

- **Usage** — the shortest path to a working run (the CLI on a sample input,
  the service started locally, the job run once), then the one or two most
  common invocations. For a library, a minimal code example.

**Every command must work as written, from a fresh clone, in that order.** Run
them when you can; a README that lies is worse than none.

## Deployment

Describe how the code reaches each environment, as the CI really does it — read
the workflows (`.github/workflows/`) or `.gitlab-ci.yml` and its `include:`,
never guess:

```markdown
| Environment | Target | Triggered by |
|-------------|--------|--------------|
| dev | `<project-dev>` | `<dev trigger, as in the CI>` |
| prd | `<project-prd>` | `<prd trigger, as in the CI>` |
```

Manual commands only when a step is really manual (a one-off data copy, a
Terraform apply outside CI). A library publishes instead of deploying: say where
(package index, registry) and on what trigger.

## What stays out

- **A folder tree** — derivable from the code and stale after the next change.
  Name the one or two entry points instead (`src/<package>/cli.py`).
- **The design and its why** → `ARCHITECTURE.md` via the `architecture-md-manager`
  skill. The first time a *why* paragraph lands here, move it there.
- **Diagrams** — normally none. Exception: a project with no `ARCHITECTURE.md`
  may carry **one** small diagram in Description showing its concrete sources and
  targets — a Mermaid flowchart (≤ 6 nodes) or a small ASCII sketch (≤ 6 lines);
  follow the `mermaid-diagram-conventions` skill. A purely linear flow needs
  neither: one line of text (`Flow: partner SFTP → landing bucket → raw → curated`).
- **Conventions** owned by a skill (naming, Dockerfile, CI) → name the skill.
- **History** — changelog, "recently changed", PR numbers: git and the
  Releases page hold them.

## Keeping it honest

- **Update the README in the same PR as the code it describes** — a new
  variable, a renamed command, a new environment, a changed CI trigger. This is
  the rule the `AGENTS.md` *Docs in sync* section reminds every agent of.
- **Links**: relative inside the repo, `https://` outside. After moving a heading,
  check the anchors that point at it.
- **Length is a smell**: past ~150 lines, the *why* or a skill's content has
  crept in — move it out and link.
- **The deletion test**: if removing a line would not stop someone from
  installing, running, testing or deploying the project, it does not belong here.
- Write in **English**.

## Usage by generator skills

A generator calls this skill in `create` mode with the inputs it already holds —
`PROJECT_NAME`, `DESCRIPTION`, the catalog pattern, the run and deploy commands
of what it generated — and lets it render the README; it does not ship its own
README template.
