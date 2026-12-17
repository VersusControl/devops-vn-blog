#!/bin/sh
# Read-only checks for CVE-2026-130877 (External Secrets Operator token fallback).
# Runs against the cluster your current kubectl context points at. Changes nothing.
# Usage: ./check-cluster.sh <user-to-test> <namespace-they-edit> [eso-namespace] [eso-service-account]
set -u
USER_TO_TEST=${1:?usage: $0 <user> <namespace> [eso-namespace] [eso-sa]}
NS=${2:?usage: $0 <user> <namespace> [eso-namespace] [eso-sa]}
ESO_NS=${3:-external-secrets}
ESO_SA=${4:-external-secrets}
CTRL="system:serviceaccount:${ESO_NS}:${ESO_SA}"

echo "== 1. Which version runs? (image tag of each deployment)"
kubectl get deploy -n "$ESO_NS" -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{..image}{"\n"}{end}'

echo
echo "== 2. May ${USER_TO_TEST} write secret stores in ${NS}?"
printf 'create secretstores: '
kubectl auth can-i create secretstores.external-secrets.io --as="$USER_TO_TEST" -n "$NS"

echo
echo "== 3. Which roles fold into the built-in edit role?"
kubectl get clusterrole -l rbac.authorization.k8s.io/aggregate-to-edit=true -o name

echo
echo "== 4. Who holds edit or admin in a namespace? (each of them can write stores)"
kubectl get rolebindings -A -o json | jq -r '
  .items[] | select(.roleRef.kind == "ClusterRole" and (.roleRef.name == "edit" or .roleRef.name == "admin"))
  | [.metadata.namespace, .roleRef.name, ([.subjects[]? | "\(.kind)/\(.name)"] | join(","))] | @tsv'

echo
echo "== 5. What may the controller's own token do?"
printf 'list secrets in all namespaces:        '
kubectl auth can-i list secrets -A --as="$CTRL"
printf 'create a token for any service account: '
kubectl auth can-i create serviceaccounts --subresource=token -A --as="$CTRL"
