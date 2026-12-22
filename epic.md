# Epic: multicloud Kubernetes with Karmada, Istio ambient and Kyverno

**Goal:** one command brings up two connected clusters with scheduling, a service mesh and tenant isolation. It works first on a laptop with kind, then on EKS and GKE.

**Rules for every phase**

- A phase is finished only when every "Done when" item passes.
- Every script can be run again safely.
- Versions come only from `versions.env`.
- No cloud account is touched before phase 7, and only budget alerts are created there before phase 8.

| Phase | Stage | Result |
| --- | --- | --- |
| 0 | Local | Repo skeleton, pinned versions, tool check |
| 1 | Local | Two kind clusters that can reach each other |
| 2 | Local | Karmada schedules podinfo across both |
| 3 | Local | Istio ambient connects both clusters |
| 4 | Local | Kyverno and two isolated tenants |
| 5 | Local | Failover works |
| 5b | Local | Autoscaling and the standard Kubernetes features work through Karmada |
| 6 | Local | One command builds and tests everything |
| 7 | Cloud | Terraform written and reviewed, no clusters created |
| 8 | Cloud | EKS and GKE up, then cleanly destroyed |
| 9 | Cloud | Full bootstrap and tests pass on EKS and GKE |

---

## Local stage

### Phase 0: Foundation

- [x] Create the folder layout from the README
- [x] Add `versions.env` with pinned versions of Kubernetes, kind, Karmada, Istio, Kyverno, podinfo and the Gateway API
- [x] Confirm Kubernetes 1.36 is available for kind, EKS and GKE; fall back to 1.35 if not
- [x] Add a check script for required tools, their versions and free memory
- [x] Add a `Makefile`, and a `.gitignore` covering Terraform state, kubeconfigs and certificates

**Done when**

- [x] The check script passes on the laptop, and names any missing tool when one is absent

### Phase 1: Two kind clusters

- [x] Create `member1` (stands in for EKS) and `member2` (stands in for GKE), one node each, with separate pod and service ranges
- [x] Add load balancer support for kind
- [x] Make each cluster's API server reachable from inside the other
- [x] Measure memory use

**Done when**

- [x] A pod in each cluster can reach the other cluster's API server
- [x] A `LoadBalancer` service gets an address in both clusters
- [x] Measured memory leaves room for the remaining tools (whole system estimated at 7 GB, limit 8 to 11 GB)

### Phase 2: Karmada and scheduling

- [x] Install Karmada on `member2`
- [x] Join both clusters to it, including `member2` itself
- [x] Deploy podinfo `web` and `api` through Karmada
- [x] Add propagation policies: `web` on `member1` only, `api` split 70/30
- [x] Add an override policy that stamps each replica with its cluster's name

**Done when**

- [x] Karmada shows both clusters as ready
- [x] `api` replicas are split 70/30
- [x] `web` runs only on `member1`
- [x] Responses name the cluster that served them

### Phase 3: Istio ambient mesh

- [x] Create one root certificate and an intermediate for each cluster
- [x] Install the Gateway API definitions and Istio ambient on both clusters
- [x] Install the east-west gateways and link the clusters
- [x] Mark `api` as a service shared by both clusters
- [x] Deploy the load generator on `member2`

**Done when**

- [x] `web` on `member1` gets answers from `api` replicas on both clusters
- [x] Istio reports that traffic as mTLS
- [x] The load generator reports the share of answers from each cluster

### Phase 4: Kyverno and tenants

- [x] Install Kyverno on both clusters
- [x] Create tenants A and B through Karmada: namespace, access rules, quota, network policy and Istio authorization policy
- [x] Move the phase 2 workload into tenant A, and give tenant B its own `web` on each cluster
- [x] Add Kyverno rules through Karmada: no privileged pods, resource limits required, tenant label required. Use `ValidatingPolicy`, not the removed `ClusterPolicy`

**Done when**

- [x] Tenant A cannot reach tenant B, and the reverse, within and across clusters
- [x] A tenant user cannot read the other tenant's resources
- [x] A privileged pod and a pod without limits are rejected on both clusters
- [x] A deployment over quota does not get its extra pods

### Phase 5: Failover

- [x] Turn on Karmada's failover setting, which is off by default
- [x] Configure the taint that moves replicas off a failed cluster
- [x] Script a failure of `member1` and its recovery

**Done when**

- [x] With `member1` stopped, all `api` replicas run on `member2`
- [x] The load generator recovers, and the length of the interruption is recorded
- [x] After recovery, the 70/30 split can be restored

Failure of `member2` is out of scope, because Karmada runs there.

### Phase 5b: Autoscaling and standard features

Added on 22 December 2026, after the plan was agreed. It is numbered 5b so the cloud phases keep their numbers.

- [x] Turn on Karmada's metrics adapter, and install metrics-server on both clusters
- [x] Add a `FederatedHPA` that scales one workload across both clusters by CPU
- [x] Add a `CronFederatedHPA` that scales on a schedule
- [x] Turn on dependency propagation, so ConfigMaps and Secrets follow the workloads that use them
- [x] Deploy one sample of each: rolling update, Job, CronJob, StatefulSet with a volume, DaemonSet, disruption budget

**Done when**

- [x] Under load the `FederatedHPA` adds replicas on both clusters, and removes them when the load stops
- [x] The `CronFederatedHPA` changes the replica count at its set time
- [x] A rolling update through Karmada replaces every pod on both clusters while the service keeps answering, and can be rolled back
- [x] A ConfigMap and a Secret arrive with the workload that uses them, and a changed value reaches the pods
- [x] A Job's completions are divided between the clusters and Karmada shows it complete, and a CronJob fires on both
- [x] A StatefulSet keeps its data when its pod is deleted
- [x] A DaemonSet runs on every node of both clusters
- [x] A disruption budget blocks an eviction that would break it
- [x] Logs and a shell in a member's pod can be opened through Karmada
- [x] The whole system still fits the memory limit

### Phase 6: One-command local bootstrap

> Paused on 2026-12-22. [Where it stands and how to resume](docs/phases/phase-6-one-command.md)

- [x] Join the steps above into one bootstrap that takes two cluster connections and knows nothing about kind
- [x] Add `make local-up`, `make local-down` and `make test`
- [x] Turn every "Done when" check from phases 1 to 5b into a script in `tests/`

**Done when**

- [ ] `make local-up` then `make test` passes from a clean start
- [ ] Running `make local-up` a second time changes nothing and still passes
- [ ] A bootstrap interrupted partway finishes when run again

---

## Cloud stage

Phase 7 needs an AWS account and a GCP project with billing, with the `aws` and `gcloud` CLIs logged in.

### Phase 7: Terraform, planned only

- [ ] Write the AWS module: network, EKS, two spot nodes, firewall rules
- [ ] Write the GCP module: network, zonal GKE, three spot nodes, firewall rules
- [ ] Keep Terraform state in a local file outside git
- [ ] Tag every resource so leftovers can be found
- [ ] Add budget alerts through `make cloud-init`

**Done when**

- [ ] `terraform validate` and `terraform plan` succeed for both clouds
- [ ] The plan and the cost estimate (about $0.41 an hour) are reviewed and approved
- [ ] Budget alerts are active on both accounts

### Phase 8: Clusters up and down

- [ ] Run Terraform to create EKS and GKE
- [ ] Repeat the phase 1 connectivity checks across clouds
- [ ] Add `make cloud-down`: remove load balancers, destroy everything, then list leftovers by tag

**Done when**

- [ ] Each cluster can reach the other's API server
- [ ] `make cloud-down` finishes and finds nothing left in either account

### Phase 9: Full cloud bootstrap

- [ ] Add cloud settings to `environments/`, including Istio's GKE option
- [ ] Add `make cloud-up`: Terraform, then the same bootstrap as local
- [ ] Run `make test` against the cloud copy
- [ ] Simulate losing EKS and repeat the failover test
- [ ] Destroy everything and compare the bill with the estimate

**Done when**

- [ ] `make cloud-up` then `make test` passes from nothing, in one go
- [ ] The bootstrap scripts are the same ones used locally, with only settings changed
- [ ] `make cloud-down` leaves nothing behind
- [ ] Actual cost is recorded in the README

---

## Out of scope for now

- Argo CD or another GitOps tool
- Shared or remote Terraform state
- Surviving the loss of GKE, which would need Karmada on its own cluster
- Adding nodes automatically (cluster autoscaler or Karpenter). kind cannot do it, so it could only be a cloud addition
- Monitoring dashboards, unless the memory measured in phase 1 leaves room
