#!/usr/bin/env bash
# Claude Code PostToolUse hook (Edit|Write): run the repo's pre-commit hooks
# on the file Claude just wrote. Fixers apply silently; what is still failing
# goes back to Claude (exit 2), so it fixes it before moving on.
set -uo pipefail

file=$(jq -r '.tool_input.file_path // empty')
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
[[ -n "$file" && -f "$file" && -f .pre-commit-config.yaml ]] || exit 0
command -v pre-commit >/dev/null || exit 0

# First run lets the fixers rewrite the file; the second reports what is left.
pre-commit run --files "$file" >/dev/null 2>&1 && exit 0
if ! out=$(pre-commit run --files "$file" 2>&1); then
  grep -v -E '(Passed|Skipped)$' <<<"$out" >&2
  exit 2
fi
