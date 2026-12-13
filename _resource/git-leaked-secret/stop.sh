#!/usr/bin/env bash
# Removes the lab container. Nothing outside it was changed.
docker rm -f dvn-git-leak-lab >/dev/null 2>&1 && echo "lab container removed"
