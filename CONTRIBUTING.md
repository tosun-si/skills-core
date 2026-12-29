# 🤝 Contributing Guide

## Adding a new skill

### 0. First, check it doesn't already exist

Skills are usually added by an AI agent, so **check for overlap before creating
one** (a duplicate *name* is auto-rejected by CI, but semantic *overlap* is not):

```bash
scripts/skills-catalog.sh --list   # every skill's name + description, straight from SKILL.md
```

If an existing skill already covers the capability, **extend it** — or **extract
a shared skill** both can reference — rather than adding an overlapping one.
Don't use the README table for this check; use `--list`.

### 1. Skill structure

Each skill is a standard [Agent Skill](https://agentskills.io) — a directory
whose only required file is `SKILL.md`:

```
skills/<domain>/<skill-name>/
├── SKILL.md            # Required: name + description + instructions
├── scripts/            # Optional: code the agent runs (not loaded in context)
├── references/         # Optional: docs read only when SKILL.md says so
└── assets/             # Optional: files copied into the output (templates, configs)
```

No per-skill `README.md` (the validator flags extra files at a skill root, and a
second doc rots), no `VERSION`, no per-skill `CHANGELOG.md` — see **Versioning**.

### 2. `SKILL.md` format

The frontmatter carries **only** `name` and `description` — the two fields the
standard requires:

```markdown
---
name: skill-name
description: What the skill does AND when to use it — include the keywords that
  make the agent trigger it (this drives both auto-matching and the / picker).
---

# Skill Name

## Context
...

## Conventions
...

## Code Template
...

## Examples
...
```

Rules enforced by CI ([`skill-validator`](https://github.com/agent-ecosystem/skill-validator)
`check --strict`):

- `name`: 1–64 chars, lowercase `a-z 0-9` and hyphens, no leading/trailing/double
  hyphen, and **must equal the folder name**.
- `description`: 1–1024 chars, non-empty, no keyword stuffing.
- Keep `SKILL.md` under ~500 lines / 5 000 tokens; move detail into
  `references/` (one topic per file) and tell the agent *when* to read it.
- Links must resolve, and no orphan files at the skill root.

### 3. Pre-merge checklist

Once per clone, with [mise](https://mise.jdx.dev) installed:

```bash
mise trust && mise install
pre-commit install   # pre-commit and commit-msg hooks
```

- [ ] Checked for overlap with `scripts/skills-catalog.sh --list` (extend, don't duplicate)
- [ ] `SKILL.md` frontmatter has only `name` (= folder name) + `description`
- [ ] The skill name is unique across all domains **and all modules**
- [ ] `pollen validate` and `scripts/skills-catalog.sh --check-names` pass (CI runs them too)
- [ ] Regenerated the README table: `scripts/skills-catalog.sh --readme` (`mise run readme`)
- [ ] `mise run check` passes (pre-commit hooks + README table)
- [ ] `skill-validator check --strict skills/` passes
- [ ] Scripts and assets (if any) are functional and tested

### 4. Preview a skill before releasing it

A module ships no `pollen.yaml` (consumers own theirs), so write a throwaway one
at the root — `repo: local` resolves against the config's directory — and deploy
into a scratch directory, never into your real skills:

```bash
printf 'repos:\n  - repo: local\n    paths:\n      - path: skills\n        recurse: true\n' > .pollen-preview.yaml
pollen validate --config .pollen-preview.yaml
pollen update --config .pollen-preview.yaml --target /tmp/skills-preview
rm .pollen-preview.yaml          # gitignored anyway (/.pollen-*.yaml)
```

### 5. Review process

1. Branch: `feat/skills/<domain>/<skill-name>`
2. Add/modify the skill
3. Open the PR with the [`pr-groupbees`](skills/git/pr-groupbees/SKILL.md)
   conventions (Summary / What changed / Test plan, labels for release notes)
4. Merge after approval: squash by default, rebase-merge when every commit
   is a clean, self-contained step (see `pr-groupbees`)

## Versioning

Skills are **not versioned per file** — no `VERSION`, no per-skill changelog, no
`version` frontmatter field (matching the Agent Skills standard and the public
Anthropic / Google skill repos). Versioning is **catalog-wide, via git tags**:

- The **repo commit** is the working version; consumers should not track it.
- Releases are catalog-wide semver tags (`vX.Y.Z`) cut with
  [`tag-groupbees`](skills/git/tag-groupbees/SKILL.md).
- The **GitHub Releases page is the changelog** — no hand-maintained
  `CHANGELOG.md` to keep in sync.
- Consumers pin a release in their `pollen.yaml` — how is in the `pollen`
  skill.

## Naming conventions

- **Folders / skill names**: `kebab-case`, unique across domains *and* modules
  (they install flat and map to a single `/<name>`)
- **Domains**: `cicd`, `docker`, `docs`, `env`, `gcp`, `git`, `java`, `meta`, `python`,
  `terraform`
- **Branches**: `feat/skills/<domain>/<name>`, `fix/skills/<domain>/<name>`
- **Commits**: descriptive titles, no Conventional Commits prefix, no
  `Co-Authored-By` trailer — see
  [`commit-groupbees`](skills/git/commit-groupbees/SKILL.md)
