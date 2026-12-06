#!/usr/bin/env bash
# Asks a short `claude -p` session to run scrub-check/count-env.sh, once as is and once with
# CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1, to show which session variables reach its shell commands.
set -euo pipefail
cd "$(dirname "$0")/scrub-check"
MODEL_ARGS=(); [ -n "${MODEL:-}" ] && MODEL_ARGS=(--model "$MODEL")
P='Run ./count-env.sh and reply with its two output lines exactly, no code fences, nothing else.'
ask() { claude -p "$P" "${MODEL_ARGS[@]}" --allowedTools 'Bash(./count-env.sh)' < /dev/null 2>&1 \
          | grep -E 'MESSAGING_(TOKEN|SOCKET)='; }
echo "== default";                            ask
echo "== CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1"; CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1 ask
