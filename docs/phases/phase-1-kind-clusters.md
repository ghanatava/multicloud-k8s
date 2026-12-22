# Phase 1: Two kind clusters

## What was built

| File | Does |
| --- | --- |
| `environments/local/kind-member1.yaml`, `kind-member2.yaml` | One node each, with address ranges that do not overlap |
| `environments/local/up.sh` (`make clusters`) | Creates both clusters, caps their memory and CPU, installs MetalLB |
| `environments/local/down.sh` (`make local-down`) | Deletes them |
| `scripts/memory.sh` (`make memory`) | Shows memory used against the limit |
| `tests/10-*.sh`, `tests/11-*.sh` | The phase's checks |

| | Pods | Services | Load balancer addresses |
| --- | --- | --- | --- |
| `member1` | 10.10.0.0/16 | 10.11.0.0/16 | 172.18.255.10 to .49 |
| `member2` | 10.20.0.0/16 | 10.21.0.0/16 | 172.18.255.50 to .89 |

## What to learn

**A kind node is a container.** Each cluster here is one Docker container running a full Kubernetes node. Both sit on the same Docker network, which plays the part of the public internet between AWS and GCP.

**Pods cannot reach pods in the other cluster, only its node and load balancers.** That is also true of EKS and GKE without a VPN, so the local setup is a fair copy. It is why Istio needs east-west gateways in phase 3.

**Use names, not addresses, for the other API server.** Docker can give a node a new address after a restart. The name `member2-control-plane` keeps working and is already in the API server's certificate. The lookup goes from the pod to CoreDNS, to the node, to Docker's own DNS.

**`LoadBalancer` needs someone to provide it.** In the cloud, AWS or GCP creates the load balancer. kind has nothing, so the service would wait forever. MetalLB fills the gap: it hands out an address and answers for it on the Docker network.

## Changes from the plan

- **The clusters have hard limits.** `member1` gets 4 GB, `member2` 6 GB, and each gets 4 CPUs. That enforces the 50 to 70 percent rule. It is a ceiling, not a reservation: with a browser and an IDE open the laptop can have less than 10 GB free.
- **MetalLB instead of kind's own load balancer tool.** `cloud-provider-kind` has to keep running as a separate program with control over Docker. MetalLB runs inside the clusters and its addresses survive a restart, which the failover test needs.
- **Kubeconfigs stay in the repo,** in `.state/kubeconfigs/`. Your `~/.kube/config` is not changed.
- **The API server check verifies the certificate** against the other cluster's own CA. This proves which cluster answered, not just that something did.

## Memory

Measured with both clusters idle, without the page cache that Linux gives back when needed:

| | MB |
| --- | --- |
| `member1` | 690 |
| `member2` | 694 |
| Total | 1384 of 10000 allowed |

About 1.4 GB of the 7 GB estimate is used, leaving 5.6 GB of it for Karmada, Istio, Kyverno and podinfo.

The laptop itself is the tighter limit. It had 5.7 to 8.1 GB available during the checks with its 2 GB of swap already full, so closing large apps matters more than the 10 GB cap.

## What the verifier found

**Passed.** From a pod in each cluster it logged in to the other API server with an account from that cluster, and read back the other cluster's ID. Load balancer addresses answered from the laptop and from the other cluster. A second run of `up.sh` changed nothing.

It found problems in `up.sh` by reading it, fixed afterwards:

- **It could have deleted a good cluster.** The script guessed that creation was interrupted when a marker file was missing. It now writes a marker before creating and removes it after, so only an unfinished cluster is ever deleted.
- A failed lookup could have replaced a good kubeconfig with an empty one.
- `kind delete` could have edited your own `~/.kube/config`.

The verifier did not test creation from scratch, deletion, or a node restart. Phases 5 and 6 cover those.
