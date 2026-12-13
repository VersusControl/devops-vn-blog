#!/usr/bin/env bash
# A developer commits a config file with an API key and pushes it.
# /lab/remote.git plays the role of GitHub. The key is fake.
set -euo pipefail
cd /lab
git init -q --bare remote.git
git clone -q remote.git app 2>/dev/null
cd app
cat > app.py <<'PY'
from config import PAYMENT_API_KEY
print("charging with key", PAYMENT_API_KEY[:6] + "...")
PY
cat > config.py <<'PY'
PAYMENT_API_KEY = "dvnlabK7Qk2xP9vR4mT8sW1zL6nB3cJ5hF0gD2a"
PY
git add app.py config.py
git commit -q -m "Add payment client"
git push -q origin main
git log --oneline
