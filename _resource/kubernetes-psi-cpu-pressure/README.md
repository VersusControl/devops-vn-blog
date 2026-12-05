# Kubernetes PSI: CPU pressure lab

Example code for the article
[kubectl top Can't See Your Pods Waiting for CPU](https://devopsvn.tech/kubernetes-psi-cpu-pressure/).

A throwaway Kind cluster (Kubernetes 1.37) with a worker pinned to 2 CPUs. A busy-loop workload shows
the same CPU usage in `kubectl top` while CPU pressure (PSI) goes from low to almost 100%.

Every script calls `kubectl --context kind-psi-lab`, so it never touches another cluster, even if your
current context points somewhere else.

| File | Purpose |
| --- | --- |
| `kind-config.yaml` | Two nodes on `kindest/node:v1.37.0`. |
| `setup.sh` | Creates the cluster, pins the control plane to CPUs 0–1 and the worker to CPUs 2–3, and installs metrics-server for `kubectl top`. |
| `spinners.yaml` | Each Pod runs `WORKERS` busy loops on the worker node. |
| `psi.sh` | CPU usage and CPU pressure (`some.avg10`) for the node and each Pod, from the kubelet Summary API. `CTX=<context>` and `NS=<namespace>` (or `NS=all`) point it at another cluster or namespace. |
| `avg-pressure.sh` | Average of 12 node pressure readings, 10 seconds apart. |
| `psi-alerts.yaml` | Prometheus alerting rules for CPU pressure and CPU throttling. Checked with `promtool check rules`. |
| `cleanup.sh` | Deletes the lab cluster. |

Requirements: Docker with at least 4 CPUs, a Linux kernel with cgroup v2 and PSI (Docker Desktop's VM
has both), kind, kubectl, and jq.

```sh
./setup.sh

K="kubectl --context kind-psi-lab"

# Run A: 2 loops on 2 CPUs
$K apply -f spinners.yaml && $K rollout status deployment/spinners
sleep 60; $K top nodes; ./psi.sh; ./avg-pressure.sh

# Run B: 6 loops on 2 CPUs
$K scale deployment spinners --replicas=3 && $K rollout status deployment/spinners
sleep 60; $K top nodes; $K top pods; ./psi.sh; ./avg-pressure.sh

# Run C: 2 loops with a 500m CPU limit (cool down first)
$K scale deployment spinners --replicas=0; sleep 240
$K set resources deployment spinners --limits=cpu=500m
$K scale deployment spinners --replicas=1 && $K rollout status deployment/spinners
sleep 60; $K top nodes; ./psi.sh; ./avg-pressure.sh

./cleanup.sh
```
