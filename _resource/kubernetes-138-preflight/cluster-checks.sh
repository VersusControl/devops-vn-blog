#!/usr/bin/env bash
# Checks 1, 3 (kubeadm ConfigMap) and 6. Run anywhere kubectl points at the cluster.
set -uo pipefail

echo "== check 1: container runtime per node (want containerd 2.x or CRI-O 1.28+)"
kubectl get nodes -o custom-columns=NODE:.metadata.name,RUNTIME:.status.nodeInfo.containerRuntimeVersion,KUBELET:.status.nodeInfo.kubeletVersion

echo "== check 3b: cgroupDriver in the kubeadm kubelet-config ConfigMap (want no output)"
kubectl -n kube-system get cm kubelet-config -o yaml 2>/dev/null | grep cgroupDriver || echo "(no output)"

echo "== check 6: swap behavior per node (LimitedSwap needs a closer look)"
for n in $(kubectl get nodes -o name | cut -d/ -f2); do
  printf '%s ' "$n"
  kubectl get --raw "/api/v1/nodes/$n/proxy/configz" | jq -c .kubeletconfig.memorySwap
done

echo "== check 6b: Pods with a pod-level memory limit"
kubectl get pods -A -o json | jq -r '.items[]
  | select(.spec.resources.limits.memory)
  | "\(.metadata.namespace)/\(.metadata.name) node=\(.spec.nodeName) request=\(.spec.resources.requests.memory) limit=\(.spec.resources.limits.memory)"'
