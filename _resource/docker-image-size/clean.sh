#!/bin/sh
# Removes the lab images and the generated local files.
cd "$(dirname "$0")"
docker image rm imgsize:1-naive imgsize:2-delete-later imgsize:3-ignore imgsize:4-slim imgsize:5-distroless 2>/dev/null
rm -rf data logs
