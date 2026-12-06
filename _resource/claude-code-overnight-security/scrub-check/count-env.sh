#!/bin/sh
# Prints whether each variable name is present (1) or absent (0). Never prints values.
for n in CLAUDE_CODE_MESSAGING_TOKEN CLAUDE_CODE_MESSAGING_SOCKET; do
  if printenv "$n" >/dev/null; then echo "$n=1"; else echo "$n=0"; fi
done
