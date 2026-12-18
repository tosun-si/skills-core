---
name: mermaid-diagram-conventions
description: Conventions for diagrams in committed files and pull or merge requests - Mermaid in a fenced block rendered natively by GitHub and GitLab, the diagram type that answers each question, data-pipeline shapes (buckets, datasets, jobs, cloud project boundaries) and when a draw.io or image file is acceptable instead. Trigger when drawing a component, data-flow, sequence, state or entity diagram in a repository file or a PR description, when about to commit ASCII box art or a png, svg or drawio diagram, or when the user asks for a diagram or a schema. Also used by the readme-manager and architecture-md-manager skills. Skip for screenshots and plots of real data.
---

# Skill: Mermaid Diagram Conventions

## Context

**In a committed Markdown file or a PR description, a diagram is Mermaid**, in
a fenced `mermaid` block, inline where it is needed. Anything else needs a
concrete reason, not a preference. Three reasons make it the default:

- **It renders** — GitHub, GitLab and the IDE previews (JetBrains natively,
  VS Code with a Mermaid preview extension) draw it, with no tool, no export, no
  CI job.
- **It diffs** — a reviewer sees `raw --> curated` become
  `raw --> staging --> curated` in the same PR as the code change.
- **Whoever touches the code next can edit it** — no source file to find, no
  licence, no account on a drawing tool. That is why an image rots and Mermaid
  does not.

## In chat, draw what reads fastest

An answer in the terminal is not a committed file: **ASCII art is fine there**,
and Mermaid too when the same diagram is about to go into a file.

## In a file: Mermaid, or a small ASCII sketch

A committed diagram is Mermaid, with **one exception**: a small ASCII sketch is
accepted when it reads better than Mermaid — a tree, a fan-in, a short linear
flow — and only if **all** of these hold:

- **6 lines at most**, in a fenced `text` block (monospace, never in prose);
- **no boundary to show** — no cloud project, environment or trust boundary
  (those need a `subgraph`);
- **plain arrows** (`->`, `-->`) and box-drawing lines only — no `▶`, emoji or
  other symbol whose width varies with the font and shifts the line;
- **every name exists in the repo or in the cloud**, as for Mermaid.

```text
organization / folder --> resource listing: every active project
 ├── project A ┐
 ├── project B ├─ audit logs --> CLI / MCP server
 └── project C ┘
```

Past that size, or as soon as it gains a boundary or a seventh line, **rewrite it
in Mermaid** rather than extending it: a larger ASCII drawing has to be redrawn
on every change, agents misalign it, and its diff is unreadable. Diagrams in
`ARCHITECTURE.md` are always Mermaid.

## Pick the type that answers the question

| The question | The diagram |
|--------------|-------------|
| what are the pieces and what feeds what | `flowchart LR` |
| what runs where — cloud projects, environments, trust boundaries | `flowchart` with one `subgraph` per boundary |
| in what order, who waits for whom (scheduler ↔ job ↔ database) | `sequenceDiagram` |
| what states can a run / a file / a record be in | `stateDiagram-v2` |
| which entities and how they relate | `erDiagram` |

Stick to these types: newer ones (`architecture-beta`, icon packs) do not render
on every host or version. **One flowchart plus one sequence for the flow that
matters covers most projects**; a diagram that restates a heading is deleted,
not improved.

## Data-pipeline shapes

Keep one vocabulary so every diagram reads the same:

| Thing | Shape |
|-------|-------|
| bucket, database, dataset, table, queue, external store | cylinder `id[("name")]` |
| service, job, task, workflow, transformation project | rectangle `id["name"]` |
| external system, partner or team | rounded `id("name")` |
| cloud project, account or environment | `subgraph` titled with its ID |

```mermaid
flowchart LR
  partner("Partner SFTP")
  subgraph prj["<project-dev>"]
    landing[("landing bucket")]
    loader["<name>-loader job"]
    raw[("<name>_raw")]
    curated[("<name>_curated")]
  end
  bi("BI dashboards")
  partner -->|"file drop"| landing
  landing -->|"object-created event"| loader
  loader -->|"append"| raw
  raw -->|"dbt build, merge"| curated
  curated -.->|"read-only views"| bi
```

## Make it worth reading

- **Label every edge** with the mechanism: protocol, trigger, write mode,
  sync (`-->`) or async (`-.->`).
- **Name nodes exactly as the repo and the cloud name them** — the service, the
  dataset, the job. A box called `loader` when the job is `ingest-<name>` costs
  the reader the one mapping the diagram exists for.
- **`subgraph` only for real boundaries** — a cloud project, an environment, a
  trust boundary — never for tidiness.
- **One label per edge.** When several nodes share the same in- or out-edge, put
  them in a `subgraph` and link the subgraph, rather than fanning out with `&`:
  `a & b & c -->|"label"| x` repeats the label on every arrow.
- **Quote every label** (`id["text"]`) so colons, slashes and brackets parse;
  `<br/>` for a second line.
- **`LR` for a pipeline, `TB` for a hierarchy**; let Mermaid lay it out.
- **Plain renderer only** — no `%%{init}%%` theme, no colour carrying meaning on
  its own (dark mode, diff view). At most one or two `classDef` that reinforce a
  grouping.
- **About a dozen nodes is the ceiling.** Past it, split the diagram or raise the
  altitude.

## When Mermaid is not the tool

Use a drawing only when the content is genuinely spatial or freeform — a UI
wireframe, a network drawn geographically, an annotated screenshot, a
whiteboard sketch — or when an external process requires its own format (an
architecture-board document). Then:

- **Commit the editable source as the rendered file**: `name.drawio.svg` (draw.io)
  or `name.excalidraw.svg` (Excalidraw) both render on GitHub and GitLab *and*
  reopen in the editor — never a bare `.png` export or a bare `.drawio`.
- Store it **next to the document using it**, link it relatively, write real alt
  text (what it shows, not `"diagram"`).
- **Never an externally hosted image** (a wiki, a shared drive): it breaks
  offline, in a clone, and the day the page moves.

"Mermaid was awkward" is not a reason: a component graph, a sequence, a state
machine and an ER model all have a Mermaid type.

## Where diagrams go

- **`ARCHITECTURE.md`** — their usual home (the `architecture-md-manager` skill).
- **`README.md`** — normally none; at most one small flowchart (≤ 6 nodes) or
  one small ASCII sketch (see above) when the project has no `ARCHITECTURE.md`
  (the `readme-manager` skill).
- **A PR description** — freely, when it helps the reviewer; GitHub and GitLab
  render it.

## Keeping it honest

- **It describes the present** — no "planned" box, no greyed-out component.
- **It changes in the same PR as the code it describes.** A stale diagram lies
  with more authority than stale prose.
- **Everything in it exists under that name** in the repo or in the cloud.
