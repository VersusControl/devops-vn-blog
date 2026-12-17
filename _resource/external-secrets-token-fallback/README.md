# External Secrets Operator: the controller-token fallback (CVE-2026-130877)

Example code for the article
[External Secrets Bug Lets Hackers Steal Every Secret in Your Cluster](https://devopsvn.tech/external-secrets-bug-steal-every-secret/).
Tested on 2026-12-16 on Kind v0.33.0 (Kubernetes v1.37.0) with the upstream `external-secrets`
Helm chart 2.15.0. Red Hat's OpenShift build was not available to test.

Nothing here sends a token anywhere. The lab scales the controller to 0 replicas, so no store is
ever processed, and the store addresses are placeholder `example.com` domains.

| File | Purpose |
| --- | --- |
| `check-cluster.sh` | Read-only checks: version, who may write stores, aggregated roles, who holds edit or admin, and what the controller's token may do. Needs `jq`. |
| `find-stores.sh` | Lists Vault and Akeyless stores (and VaultDynamicSecret generators) that use Kubernetes sign-in without naming an identity. Read-only. Needs `jq`. |
| `store-identity-policy.yaml` | A ValidatingAdmissionPolicy that refuses those stores. Starts in `Audit` + `Warn`. |
| `kind-test.sh` | Throwaway Kind cluster with its own kubeconfig, the chart, a team user with `edit`, and two test stores. |
| `test-stores.yaml` | One store that names its identity and one that doesn't. |
| `new-store-no-identity.yaml`, `new-store-with-identity.yaml` | Two stores for the policy dry runs: `kubectl create -f <file> --as=alice --dry-run=server`. |
| `external-secret.yaml` | An ExternalSecret that copies `payments/db` from the `payments` store into the Secret `payments-db` (shown in the article; `kubectl create --dry-run=server` accepts it). |
| `stop.sh` | Deletes the lab cluster and its kubeconfig. |

## Try it on a throwaway cluster

```sh
./kind-test.sh
export KUBECONFIG="${TMPDIR:-/tmp}/kind-eso-check.kubeconfig"   # your own context stays untouched

./check-cluster.sh alice team-a
./find-stores.sh

kubectl apply -f store-identity-policy.yaml
kubectl create -f new-store-no-identity.yaml --as=alice --dry-run=server     # warning
kubectl patch validatingadmissionpolicybinding eso-store-needs-identity \
  --type=merge -p '{"spec":{"validationActions":["Deny"]}}'
kubectl create -f new-store-no-identity.yaml --as=alice --dry-run=server     # refused
kubectl create -f new-store-with-identity.yaml --as=alice --dry-run=server   # passes
./stop.sh
```

## On your own cluster

Point `kubectl` at the cluster, then run the two read-only scripts. Pass a real team user and a
namespace they edit; the last two arguments are the operator's namespace and service account if
they differ from the chart defaults:

```sh
./check-cluster.sh jane@example.com payments external-secrets external-secrets
./find-stores.sh
```

Fix every store that `find-stores.sh` lists before you switch the policy binding to `Deny`. The
policy only checks creates and updates: a store that is already saved keeps working, and keeps
using the controller's token, until you change it. On OpenShift, use Red Hat's own policy from
KCS 7151145 instead of this one.
