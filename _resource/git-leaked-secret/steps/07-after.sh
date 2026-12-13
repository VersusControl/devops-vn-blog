#!/usr/bin/env bash
# The remote is clean. Every copy made before the rewrite is not.
set -uo pipefail
cd /lab || exit 1
rm -rf fresh && git clone -q remote.git fresh
echo "$ git -C fresh log -S dvnlab --oneline        # a new clone"
git -C fresh log -S dvnlab --oneline; echo "(end)"
echo "$ git -C fresh show HEAD~1:config.py"
git -C fresh show HEAD~1:config.py
echo
echo "$ git -C teammate log -S dvnlab --oneline     # the teammate's old clone"
git -C teammate log -S dvnlab --oneline
