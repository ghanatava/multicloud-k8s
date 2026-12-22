# multicloud-k8s

A multicloud Kubernetes setup template: two clusters, one on AWS (EKS) and one on GCP (GKE), scheduled by Karmada, connected by an Istio ambient mesh, and shared safely between tenants with Kyverno.

The same setup runs locally on two [kind](https://kind.sigs.k8s.io/) clusters, so it can be tested for free before anything is created in the cloud.

> **Status: the local copy works up to phase 5b, and phase 6 is paused.** Progress is ticked off in [epic.md](epic.md), and [docs/phases](docs/phases/README.md) has notes on each phase. Anything not ticked there is still a plan.

## Architecture

![Karmada on GKE schedules workloads onto EKS and GKE, and Istio connects the two clusters](docs/architecture.svg)

| Tool | Role |
| --- | --- |
| Karmada | Decides which cluster runs each workload. Runs on the GKE cluster. |
| Istio (ambient mode) | Encrypts and routes traffic between services, within and across clouds. |
| Kyverno | Enforces tenant rules when workloads are created. |
| Terraform | Creates the AWS and GCP infrastructure. |

Because Karmada runs on the GKE cluster, losing GKE also stops scheduling. EKS keeps running what it already has. Failover is therefore tested from EKS to GKE only.

## Test workload

[podinfo](https://github.com/stefanprodan/podinfo), a small ready-made web service, deployed for two demo tenants.

| Part | Tenant | Placement | Proves |
| --- | --- | --- | --- |
| `web` | A | EKS only | Cluster affinity |
| `api`, called by `web` | A | Split 70/30, EKS to GKE | Weighted scheduling, cross-cloud mTLS, failover |
| `web` | B | One replica on each cluster | Spreading, and isolation from tenant A |
| Waypoint, a proxy in front of `api` | A | Both clusters | Calls keep working when a cluster dies |
| Load generator | A | GKE only | Share of answers from each cluster, before and during failover |
| Rule breakers | B | Rejected | Kyverno and quota enforcement |
| `shop` and small samples | demo | Both clusters | Autoscaling, jobs, storage, rolling updates |

## Commands

| Command | Does |
| --- | --- |
| `make local-up` | Downloads the pinned tools, creates two kind clusters and installs everything |
| `make test` | Runs every test. For some of them: `make test only="30 50"` |
| `make local-down` | Deletes the kind clusters |
| `make check` | Checks tools, free memory and system limits |
| `make memory` | Shows the memory the clusters use |
| `make share` | Shows each cluster's share of the answers |
| `make bootstrap` | Installs everything on clusters that already exist |
| `scripts/rebalance.sh` | Restores the 70/30 split after a failover |

The cloud commands come with phases 7 to 9: `make cloud-init`, `make cloud-up` and `make cloud-down`.

To look around, point `kubectl` at one of the clusters:

```bash
export KUBECONFIG=$PWD/.state/kubeconfigs/member1.yaml:$PWD/.state/kubeconfigs/member2.yaml:$PWD/.state/kubeconfigs/karmada.yaml
```

Local and cloud use the same bootstrap scripts. Only cluster creation and a small settings file differ.

## Repo layout

```
Makefile            commands above
versions.env        pinned versions
environments/       local settings, and cloud later
terraform/          empty until phase 7
bootstrap/          numbered install scripts
platform/           Istio, Kyverno and Karmada settings
tenants/            namespaces, quotas and rules
workloads/          podinfo and Karmada policies
tests/              one script per test
scripts/            helpers
docs/phases/        notes on each phase
```

## Requirements

- **Local:** Linux with Docker and about 6.5 GB of free memory (the clusters use about 5 GB). `make check` also tells you if a system limit is too low.
- **Cloud:** an AWS account and a GCP project, with the `aws` and `gcloud` CLIs logged in

The cloud copy is meant to run only during test sessions. The estimate is about $0.41 an hour in Mumbai on spot machines, not counting traffic between clouds. Run `make cloud-down` after each session.

Terraform state stays in a local file that is kept out of git. Do not delete it while the cloud copy is up, because `make cloud-down` needs it.

## License

See [LICENSE](LICENSE).
