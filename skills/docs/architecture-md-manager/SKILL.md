---
name: architecture-md-manager
description: Decides whether a project needs an ARCHITECTURE.md, then creates it and keeps it true - the system as it stands, in the present tense, with its components, data flow across cloud projects and external systems, design decisions and constraints. Trigger when a project spans several cloud projects or external systems, deviates from the catalog pattern it was generated from, when a why paragraph lands in a README, when a change adds, removes or rewires a component, a data store, a source or a consumer of a project that has an ARCHITECTURE.md, or when the user asks how the system fits together. Skip for install and run commands (readme-manager) and for agent context (agents-md-manager).
---

# Skill: ARCHITECTURE.md Manager

## Context

`ARCHITECTURE.md` answers **"why is it built like this, and how do the pieces
fit together?"** for someone about to change the code. It is the *why* half of
the split with the README (the `readme-manager` skill keeps the commands).

**Most projects do not need one.** A service, a job or a CLI generated from a
catalog skill follows a pattern already documented in that skill; a per-repo
`ARCHITECTURE.md` would only copy it and then drift from it. The README names
the pattern in one line, `AGENTS.md` lists the skill, and that is the
architecture.

## Step 1 — Decide: create it or not

Create (or keep) an `ARCHITECTURE.md` when **at least one** is true:

| Signal | Example |
|--------|---------|
| Data crosses **more than one boundary** the catalog pattern does not describe | reads a partner API, writes to a shared warehouse, exposes views to a BI consumer |
| The project **deviates** from the skill it was generated from, for a reason a newcomer would question | a batch loader replaced by a streaming one, a layer skipped on purpose |
| **Several components** of the repo talk to each other | an API, a worker and a scheduled job sharing a queue, with a contract between them |
| A **constraint from outside** shapes the design | personal data, a retention rule, a quota, a security exception |
| A ***why* paragraph** has landed in the README, or the README passes ~150 lines | |
| The user asks for one | |

None of them → **do not create it**. Say so in one line and stop. A project
that later meets a signal gets the file then.

## Modes

| Mode | Trigger | Behavior |
|------|---------|----------|
| `create` | A signal above holds and no `ARCHITECTURE.md` exists | Render `assets/ARCHITECTURE.md.template`, write only the sections that have something real to say, link it from the README Description and from `AGENTS.md` |
| `update` | An `ARCHITECTURE.md` exists and the change touches a component, a flow, a store, a source, a consumer or a constraint | **Rewrite** the affected section to describe the new state |

## The one rule: present tense only

The file describes the system **as it is today**. Never write:

- past changes ("the loader was moved to streaming", "since v2 …");
- migration or bootstrap history, a changelog, dated sections, "recent changes";
- PR numbers, commit hashes or ticket keys as narrative — git and the tracker
  hold that history.

A rejected alternative stays **when its reasoning still holds**, phrased as a
property of the design:

- ✅ "Reference tables are full-reloaded rather than historised: consumers need
  the current state only and the source sends a full snapshot daily."
- ❌ "We dropped history tables in March because they were too slow."

When the architecture changes, **rewrite the section** — no "previously", no
strikethrough, no appended note. The diff of the file *is* the history.

## What goes in

Render `assets/ARCHITECTURE.md.template` and keep only the sections with real
content:

- **Overview** — one paragraph and one diagram: enough to place every later
  section.
- **Components** — one short block per component, named **exactly** as in the
  repo (package, service, job, workflow): its responsibility, what it owns, what
  it does *not* do, how it talks to its neighbours (protocol, sync / async).
- **Data flow** — the two or three paths that matter, end to end: the nominal
  run, the backfill / replay, the failure and rerun path. Where it is
  idempotent, where it retries, which step is transactional.
- **Data and storage** — buckets, databases, datasets and tables owned by the
  project, who writes and who reads each, partitioning and retention when they
  are a design choice. Shape and ownership, not a column dump (the schemas and
  migrations hold that).
- **Design decisions** — the choices a newcomer would question, each with its
  trade-off: what is gained, what is given up, what the alternative could not do.
- **Constraints and invariants** — what must hold for the system to be correct
  (`a batch is loaded at most once`, `raw tables are append-only`) and what is
  imposed from outside: data classification, personal data, retention, quotas,
  org policy. The sentences that save an afternoon.
- **Limitations** — what the design does not handle and what would have to
  change to lift it. No roadmap, no dates.

## What stays out

- **Commands** (install, run, test, deploy) → README.
- **The CI machinery** (stages, runners, shared workflows) — contributor tooling.
  The artefacts the system is built into (an image, a package) stay.
- **Conventions owned by a skill** — name the skill.
- **Runbooks and one-off procedures** — a recovery procedure is not the design.
- **Project identifiers** for agents (tracker, service accounts) → `AGENTS.md`.

## Diagrams

Inline Mermaid: usually one flowchart in Overview and, when the order matters,
one sequence diagram in Data flow. **Use the `mermaid-diagram-conventions` skill**
before drawing one.

## Keeping it honest

- **Update it in the same PR as the code**, by rewriting, not appending. The
  `AGENTS.md` *Docs in sync* section reminds every agent of it.
- Every component, path, dataset and job named here exists under that name in
  the repo or in the cloud. A section about something renamed or removed lies
  with authority — fix or delete it.
- **Cross-link both ways**: the README Description links here; this file links
  the README for commands; `AGENTS.md` points here for decisions.
- Links: relative inside the repo (`src/`, `migrations/`), `https://` outside.
- Write in **English**.
