#!/usr/bin/env bash
# Find Spring Boot settings that end in "/" and can trigger CVE-2026-59414.
# Usage: ./find-trailing-slash.sh <your-project-dir>
# It checks .properties and .yml/.yaml files for endpoint path mappings,
# the Actuator base path, and the H2 console path.
dir="${1:-.}"
grep -rnE --exclude-dir=target --exclude-dir=build --exclude-dir=out --include='*.properties' --include='*.yml' --include='*.yaml' \
  '(management\.endpoints\.web\.(path-mapping\.[A-Za-z0-9-]+|base-path)|spring\.h2\.console\.path|path-mapping:|base-path:)' "$dir" \
  | grep -E '/["'"'"']?[[:space:]]*$' \
  || echo "No matching setting ends with a slash."
