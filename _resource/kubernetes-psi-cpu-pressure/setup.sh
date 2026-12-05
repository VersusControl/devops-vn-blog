#!/usr/bin/env bash
# Create the cluster, give the worker exactly 2 CPUs, and install metrics-server for kubectl top.
set -euo pipefail
# Every kubectl call names the lab context, so it can never touch another cluster.
CTX="${CTX:-kind-psi-lab}"
k() { kubectl --context "$CTX" "$@"; }
cd "$(dirname "$0")"
kind create cluster --name psi-lab --config kind-config.yaml --wait 180s
docker update --cpuset-cpus="0,1" psi-lab-control-plane >/dev/null
docker update --cpuset-cpus="2,3" psi-lab-worker >/dev/null
echo "worker CPUs: $(docker exec psi-lab-worker nproc)"
k apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.8.0/components.yaml
# kind's kubelet certificates are self-signed. Never use this flag outside a local test cluster.
k -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
k -n kube-system rollout status deployment/metrics-server --timeout=180s
