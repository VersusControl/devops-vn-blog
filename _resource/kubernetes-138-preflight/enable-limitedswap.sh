#!/usr/bin/env bash
# Test cluster only: switch one Kind node's kubelet to LimitedSwap, so check 6 has something to find.
set -euo pipefail
NODE=${1:-k138-worker}
docker exec "$NODE" sh -c '
  grep -q "^failSwapOn:" /var/lib/kubelet/config.yaml || echo "failSwapOn: false" >> /var/lib/kubelet/config.yaml
  sed -i "/^memorySwap:/d" /var/lib/kubelet/config.yaml
  printf "memorySwap:\n  swapBehavior: LimitedSwap\n" >> /var/lib/kubelet/config.yaml
  systemctl restart kubelet'
echo "kubelet on $NODE restarted with LimitedSwap"
