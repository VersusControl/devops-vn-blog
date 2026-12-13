#!/usr/bin/env bash
# A teammate clones the repository before anyone notices the key.
set -euo pipefail
cd /lab
git clone -q remote.git teammate
git -C teammate log --oneline
