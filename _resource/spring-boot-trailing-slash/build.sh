#!/usr/bin/env bash
# Build the same app on two Spring Boot versions, inside Docker (no local Java or Maven needed).
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
for v in 4.0.9 4.0.10; do
  docker run --rm -v "$PWD":/src -v sb-m2:/root/.m2 -w /src maven:3.9-eclipse-temurin-21 \
    mvn -q -B -Dboot.version="$v" -DskipTests clean package
  cp target/demo.jar "out/demo-$v.jar"
  echo "built out/demo-$v.jar"
done
