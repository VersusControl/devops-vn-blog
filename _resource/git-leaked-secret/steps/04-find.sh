#!/usr/bin/env bash
# Anyone with a clone can still find the key in history.
set -euo pipefail
cd /lab/app
echo "$ git log -S dvnlab --oneline"
git log -S dvnlab --oneline
first=$(git log -S dvnlab --format=%h | tail -1)
echo
echo "$ git show $first:config.py"
git show "$first:config.py"
