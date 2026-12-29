# pre-commit with coding agents

The agent does not need the lint rules in its context: it needs to run the
gate and react to it.

## In the project's `AGENTS.md`

```markdown
- Before committing, run `pre-commit run --files <changed files>`
  (`mise exec -- pre-commit …` when the tools come from mise).
- A fixer that changed files: review, `git add`, commit again.
- A failing checker: fix the code. Never `--no-verify`, `SKIP=`, or a new
  ignore comment without asking.
```

## Claude Code: lint each file as it is written

A `PostToolUse` hook runs pre-commit on every file Claude edits. Fixers
(formatters, whitespace) apply silently; what still fails goes back to Claude
as feedback (exit code 2), so it fixes it in the same turn instead of at
commit time.

Copy [`../scripts/claude-post-edit.sh`](../scripts/claude-post-edit.sh) to
`.claude/hooks/pre-commit-post-edit.sh` and add to `.claude/settings.json`:

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pre-commit-post-edit.sh"
          }
        ]
      }
    ]
  }
}
```

- The script needs `jq` and `pre-commit` on `PATH`, and does nothing in a
  repo without `.pre-commit-config.yaml`.
- If a hook makes every edit slow (mypy on the whole project, Spotless),
  skip it after each edit and keep it in the commit gate: prefix the command
  with `SKIP=mypy,spotless`. `SKIP` is fine here because the commit still runs
  every hook.
- The commit gate stays: the post-edit hook is a fast feedback loop, not a
  replacement.
