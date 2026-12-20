#!/bin/sh
# Builds the five versions of the same app, checks that each one answers, and prints its size.
set -eu
cd "$(dirname "$0")"
[ -f data/db-dump.sql ] || ./make-local-files.sh
port=8101
printf '%-16s %10s  %s\n' IMAGE SIZE HEALTH
for f in Dockerfile.1-naive Dockerfile.2-delete-later Dockerfile.3-ignore Dockerfile.4-slim Dockerfile.5-distroless; do
  tag="imgsize:${f#Dockerfile.}"
  docker build -q -f "$f" -t "$tag" . >/dev/null
  size=$(docker image inspect "$tag" --format '{{.Size}}')
  cid=$(docker run -d --rm -p "$port:8000" "$tag")
  health=fail
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if out=$(curl -fsS "http://127.0.0.1:$port/health" 2>/dev/null); then health=$out; break; fi
    sleep 1
  done
  docker stop "$cid" >/dev/null
  printf '%-16s %7d MB  %s\n' "${f#Dockerfile.}" $((size / 1000000)) "$health"
  port=$((port + 1))
done
