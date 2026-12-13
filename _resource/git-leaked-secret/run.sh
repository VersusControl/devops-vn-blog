#!/usr/bin/env bash
# Runs one lab step inside the container, for example: ./run.sh 01
set -euo pipefail
for f in "$(dirname "$0")"/steps/"$1"-*.sh; do
  [ -e "$f" ] || { echo "no step $1"; exit 1; }
  docker exec dvn-git-leak-lab bash "/steps/$(basename "$f")"
done
