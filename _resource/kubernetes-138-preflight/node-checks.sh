#!/bin/sh
# Checks 2 and 3. Run on each node (as root), or pipe in with: docker exec -i <node> sh < node-checks.sh
echo "== check 2: cgroup version (want cgroup2fs)"
stat -fc %T /sys/fs/cgroup/

echo "== check 3: cgroupDriver in the kubelet config (want no output)"
grep -n cgroupDriver /var/lib/kubelet/config.yaml || echo "(no output)"
