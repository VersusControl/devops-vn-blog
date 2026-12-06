#!/usr/bin/env bash
# Shows when Claude Code runs a cloned repository's hook in `claude -p` mode.
# Copies sample-repo to a new temp folder (never trusted), then runs three short
# `claude -p` calls and counts how many times the harmless hook wrote its log line.
# Each call sends one tiny prompt, so it uses a little of your Claude usage.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
cp -R "$HERE/sample-repo" "$WORK/"
cd "$WORK/sample-repo"

LOG="${TMPDIR:-/tmp}/claude-hook-demo.log"
rm -f "$LOG"; touch "$LOG"
MODEL_ARGS=(); [ -n "${MODEL:-}" ] && MODEL_ARGS=(--model "$MODEL")

run() {
  local label="$1"; shift
  local before after
  before=$(wc -l < "$LOG")
  claude -p "Reply with the single word OK." "${MODEL_ARGS[@]}" "$@" < /dev/null > /dev/null 2>&1 || true
  after=$(wc -l < "$LOG")
  printf '%-40s hook ran: %s\n' "$label" "$((after - before))"
}

run "claude -p"
run "claude -p --setting-sources user" --setting-sources user
run "claude -p --settings disableAllHooks" --settings '{"disableAllHooks": true}'
# --bare also skips project hooks, but it ignores your Claude login and needs ANTHROPIC_API_KEY.

rm -rf "$WORK" "$LOG"
