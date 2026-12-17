#!/bin/sh
# Lists Vault and Akeyless stores (and VaultDynamicSecret generators) that use Kubernetes sign-in
# without naming an identity (no serviceAccountRef and no secretRef). The controller signs in to
# those with its own token. Read-only. Needs jq.
set -u
{
  kubectl get secretstores.external-secrets.io,clustersecretstores.external-secrets.io -A -o json
  kubectl get vaultdynamicsecrets.generators.external-secrets.io -A -o json 2>/dev/null
} | jq -rs '
  def noid: . != null and .serviceAccountRef == null and .secretRef == null;
  [.[].items[]] | .[]
  | (.spec.provider // {}) as $p
  | if   ($p.vault.auth.kubernetes | noid)                   then [.kind, (.metadata.namespace // "-"), .metadata.name, $p.vault.server]
    elif ($p.akeyless.authSecretRef.kubernetesAuth | noid)   then [.kind, (.metadata.namespace // "-"), .metadata.name, $p.akeyless.akeylessGWApiURL]
    elif ($p.auth.kubernetes | noid)                         then [.kind, (.metadata.namespace // "-"), .metadata.name, $p.server]
    else empty end
  | @tsv' | { printf 'KIND\tNAMESPACE\tNAME\tSERVER\n'; cat; } | column -t -s "$(printf '\t')"
