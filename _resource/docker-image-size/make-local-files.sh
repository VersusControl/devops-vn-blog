#!/bin/sh
# Creates the files a real project folder collects on a laptop: a local database dump and
# application logs. They are not part of the app, and they are ignored by Git.
set -eu
cd "$(dirname "$0")"
mkdir -p data logs
dd if=/dev/urandom of=data/db-dump.sql bs=1m count=120 2>/dev/null
dd if=/dev/urandom of=logs/app.log bs=1m count=30 2>/dev/null
du -sh data logs
