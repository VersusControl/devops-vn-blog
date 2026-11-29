#!/usr/bin/env bash
# Start a throwaway Debian container with a 200 MB tmpfs at /data,
# install lsof and logrotate, and copy the lab files in.
set -euo pipefail
cd "$(dirname "$0")"

docker rm -f disk-lab >/dev/null 2>&1 || true
docker run -d --name disk-lab --tmpfs /data:size=200m,mode=755 debian:12-slim sleep infinity >/dev/null
docker exec disk-lab sh -c 'apt-get update -qq && apt-get install -y -qq lsof logrotate procps >/dev/null'
docker cp app.sh disk-lab:/usr/local/bin/app.sh
docker cp logrotate-create.conf disk-lab:/etc/logrotate-create.conf
docker cp logrotate-postrotate.conf disk-lab:/etc/logrotate-postrotate.conf
docker cp logrotate-copytruncate.conf disk-lab:/etc/logrotate-copytruncate.conf
# logrotate ignores config files not owned by root.
docker exec disk-lab chown root:root /etc/logrotate-create.conf /etc/logrotate-postrotate.conf /etc/logrotate-copytruncate.conf /usr/local/bin/app.sh
echo "disk-lab is ready"
