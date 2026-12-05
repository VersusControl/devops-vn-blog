#!/usr/bin/env bash
# Ask both apps the same questions, without logging in.
for port in 8091 8092; do
  [ "$port" = 8091 ] && echo "== Spring Boot 4.0.9" || echo "== Spring Boot 4.0.10"
  for p in /hello /actuator/health /actuator/env-admin; do
    printf "%-26s %s\n" "GET $p" "$(curl -s -o /dev/null -w '%{http_code}' "localhost:$port$p")"
  done
done
