#!/usr/bin/env bash
# Builds the lab image and starts a long-running lab container. Everything happens inside it.
set -euo pipefail
cd "$(dirname "$0")"
docker build -q -t dvn-git-leak-lab . >/dev/null
docker rm -f dvn-git-leak-lab >/dev/null 2>&1 || true
docker run -d --name dvn-git-leak-lab -v "$PWD/steps:/steps:ro" dvn-git-leak-lab sleep infinity >/dev/null
echo "lab container started"
