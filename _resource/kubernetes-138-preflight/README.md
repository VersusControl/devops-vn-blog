# Kubernetes 1.38 preflight checks

Example code for the article
[Six Checks Before You Upgrade to Kubernetes 1.38](https://devopsvn.tech/kubernetes-138-upgrade-checks/).
Tested on 2026-11-29 on Kind v0.33.0 with `kindest/node:v1.37.0` (containerd 2.3.4, cgroup v2).
Kubernetes 1.38 itself was not available to test.

| File | Purpose |
| --- | --- |
| `kind-config.yaml` | A throwaway cluster: one control plane, one worker, Kubernetes 1.37.0. |
| `cluster-checks.sh` | Checks 1, 3 (the kubeadm ConfigMap) and 6. Runs wherever `kubectl` points at the cluster. Needs `jq`. |
| `node-checks.sh` | Checks 2 and 3 (the kubelet file). Runs on a node as root. |
| `enable-limitedswap.sh` | Test clusters only: switches one Kind node's kubelet to `LimitedSwap`. |
| `batch-worker.yaml` | A Pod with pod-level resources, memory request = limit. |
| `sample-repo/` | A script that still sets `KUBECTL_PORT_FORWARD_WEBSOCKETS`, for check 4. |
| `sample-kuberc.yaml` | A kuberc allowlist entry that still uses `name`, for check 5. Needs `yq`. |

```sh
kind create cluster --name k138 --config kind-config.yaml
./enable-limitedswap.sh k138-worker
kubectl apply -f batch-worker.yaml

./cluster-checks.sh
for n in k138-control-plane k138-worker; do docker exec -i "$n" sh < node-checks.sh; done

grep -rnE 'KUBECTL_(REMOTE_COMMAND|PORT_FORWARD)_WEBSOCKETS' sample-repo
yq '.credentialPluginAllowlist[] | select(has("name"))' sample-kuberc.yaml

kind delete cluster --name k138
```

On a real cluster, run `node-checks.sh` on one node from every node pool, and the two `grep`/`yq`
checks against your own repositories and every machine's `~/.kube/kuberc`.
