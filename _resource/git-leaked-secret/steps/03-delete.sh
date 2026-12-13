#!/usr/bin/env bash
# The developer notices, deletes the key from the file, and pushes the fix.
set -euo pipefail
cd /lab/app
cat > config.py <<'PY'
import os
PAYMENT_API_KEY = os.environ["PAYMENT_API_KEY"]
PY
git commit -q -am "Read payment key from the environment"
git push -q origin main
git log --oneline
echo "$ git grep dvnlab        # search every file in the latest commit"
git grep dvnlab || echo "(no match)"
