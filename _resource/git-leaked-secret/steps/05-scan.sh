#!/usr/bin/env bash
# gitleaks: scanning only the current files misses it; scanning history finds it.
set -uo pipefail
cd /lab/app || exit 1
echo "$ gitleaks dir ."
gitleaks dir . --no-banner --no-color 2>&1 | grep -E "leaks found|no leaks"
echo
echo "$ gitleaks git ."
gitleaks git . --no-banner --no-color --redact -v 2>&1 | grep -E "^(Finding|Secret|RuleID|File|Line|Commit):|leaks found|no leaks"
