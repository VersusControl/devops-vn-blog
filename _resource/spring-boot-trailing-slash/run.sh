#!/usr/bin/env bash
# Start both builds: 4.0.9 on port 8091, 4.0.10 on port 8092.
# Extra arguments are passed to both apps, for example:
#   ./run.sh --management.endpoints.web.path-mapping.env=env-admin
set -euo pipefail
cd "$(dirname "$0")"
docker rm -f sb-409 sb-4010 >/dev/null 2>&1 || true
docker run -d --name sb-409  -p 8091:8080 -v "$PWD/out":/app eclipse-temurin:21-jre java -jar /app/demo-4.0.9.jar  "$@" >/dev/null
docker run -d --name sb-4010 -p 8092:8080 -v "$PWD/out":/app eclipse-temurin:21-jre java -jar /app/demo-4.0.10.jar "$@" >/dev/null
for _ in $(seq 1 40); do
  curl -s -o /dev/null localhost:8091/hello && curl -s -o /dev/null localhost:8092/hello && break
  sleep 2
done
echo "4.0.9 on :8091, 4.0.10 on :8092"
