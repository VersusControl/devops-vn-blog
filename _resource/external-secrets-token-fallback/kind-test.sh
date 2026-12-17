#!/bin/sh
# Builds a throwaway Kind cluster to try the checks and the policy. Uses its own kubeconfig, so your
# current kubectl context is never changed. The controller is scaled to 0: no store is ever processed
# and nothing is sent anywhere.
set -eu
cd "$(dirname "$0")"
export KUBECONFIG="${TMPDIR:-/tmp}/kind-eso-check.kubeconfig"
kind create cluster --name eso-check --kubeconfig "$KUBECONFIG"
helm install external-secrets external-secrets --repo https://charts.external-secrets.io \
  --version 2.15.0 -n external-secrets --create-namespace --wait
kubectl -n external-secrets scale deploy external-secrets --replicas=0

# A team user with the built-in edit role in one namespace.
kubectl create namespace team-a
kubectl create rolebinding alice-edit --clusterrole=edit --user=alice -n team-a
kubectl apply -f test-stores.yaml
echo
echo "Ready. In this shell run:  export KUBECONFIG=$KUBECONFIG"
