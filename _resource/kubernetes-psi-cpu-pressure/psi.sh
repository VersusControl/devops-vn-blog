#!/usr/bin/env bash
# Show CPU usage and CPU pressure (PSI) side by side, for the node and for each Pod.
# Usage: ./psi.sh [node-name]
#   CTX=<context>   which cluster to ask (default: the lab, kind-psi-lab)
#   NS=<namespace>  which Pods to list (default: default; NS=all lists every namespace)
# Every kubectl call names the lab context, so it can never touch another cluster.
CTX="${CTX:-kind-psi-lab}"
k() { kubectl --context "$CTX" "$@"; }
node="${1:-psi-lab-worker}"
ns="${NS:-default}"
k get --raw "/api/v1/nodes/$node/proxy/stats/summary" | jq -r --arg ns "$ns" '
  def pct: (. * 100 | round / 100);
  "NODE  cpu=\((.node.cpu.usageNanoCores / 1e6) | round)m  pressure(some.avg10)=\(.node.cpu.psi.some.avg10 | pct)%",
  (.pods[]
   | select(.cpu.psi != null and ($ns == "all" or .podRef.namespace == $ns))
   | "POD   \(.podRef.name)  cpu=\((.cpu.usageNanoCores // 0) / 1e6 | round)m  pressure=\(.cpu.psi.some.avg10 | pct)%")'
