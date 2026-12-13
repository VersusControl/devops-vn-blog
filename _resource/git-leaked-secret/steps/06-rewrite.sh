#!/usr/bin/env bash
# After rotating the key: rewrite history on a fresh mirror clone, then force-push.
set -euo pipefail
cd /lab
rm -rf cleanup.git
git clone -q --mirror remote.git cleanup.git
cd cleanup.git
printf 'literal:dvnlabK7Qk2xP9vR4mT8sW1zL6nB3cJ5hF0gD2a==>***REMOVED***\n' > /tmp/replacements.txt
git filter-repo --replace-text /tmp/replacements.txt --force 2>&1 | tail -2
git push -q --force --mirror /lab/remote.git
# On a server you control, expire old references so the old objects are really deleted.
git -C /lab/remote.git reflog expire --expire=now --all
git -C /lab/remote.git gc -q --prune=now
echo "--- remote history now:"
git -C /lab/remote.git log --oneline
