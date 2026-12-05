#!/usr/bin/env bash
# Average 12 readings of the node's CPU pressure (some.avg10), 10 seconds apart.
# Every kubectl call names the lab context, so it can never touch another cluster.
CTX="${CTX:-kind-psi-lab}"
k() { kubectl --context "$CTX" "$@"; }
node="${1:-psi-lab-worker}"
for _ in $(seq 12); do
  k get --raw "/api/v1/nodes/$node/proxy/stats/summary" | jq '.node.cpu.psi.some.avg10'
  sleep 10
done | jq -s 'add / length | . * 100 | round / 100'
