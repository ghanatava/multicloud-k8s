# Phase 4: Kyverno and tenants

## What was built

| File | Does |
| --- | --- |
| `bootstrap/30-kyverno.sh` | Installs Kyverno on both clusters and sends the rules out through Karmada |
| `platform/kyverno/policies.yaml` | The rules for tenant pods |
| `tenants/tenant.yaml` | Everything one tenant gets |
| `tenants/a.env`, `b.env` | A tenant's name and quota. Adding a tenant means adding one of these |
| `bootstrap/40-tenants.sh` | Creates every tenant in that folder |
| `workloads/tenant-b/` | Tenant B's own `web`, one replica on each cluster |
| `tests/40-*.sh` to `tests/43-*.sh` | The phase's checks |

## What to learn

**A namespace separates nothing by itself.** By default any pod can call any other pod, and one tenant can use up all the memory. Each kind of isolation needs its own tool:

| Threat | Stopped by |
| --- | --- |
| Tenant A reads or changes B's resources | RBAC: a Role in A's namespace only |
| A's pods call B's pods | Network policy and Istio authorization policy |
| A uses up the cluster | Resource quota |
| A's pod takes over the node, and B with it | Kyverno: no privileged pods, host network or host files |

**Why two network walls.** The network policy looks at packets. A call from the other cluster arrives from Istio's gateway, whoever sent it, so the network policy has to let it in. The authorization policy looks at the caller's certificate, which still names the original namespace. Only that one holds across clusters.

**Network policies change in a mesh.** ztunnel wraps all pod traffic and sends it to port 15008. A policy that only allows port 80 would block everything.

**Kyverno runs at admission.** The API server asks Kyverno before it stores a pod, so a bad pod never exists. A quota is different: the Deployment is accepted, and its extra pods are refused when they are created. The reason shows up in the Deployment's `ReplicaFailure` condition.

**`ValidatingPolicy` replaced `ClusterPolicy`.** Rules are written in CEL, the expression language Kubernetes itself uses. Kyverno 1.20 applies a pod rule to Deployments and Jobs too, so mistakes surface early.

**Karmada has to know a resource type before it can copy it.** Its API server starts without Kyverno's or Istio's types. The scripts copy those definitions over first.

**The control plane needs the same walls.** Tenants deploy through Karmada's API, so the Roles apply there as well as on each cluster.

## Changes from the plan

- **More rules than planned.** The plan named privileged pods, limits and labels. Other settings give the same access to the node, so host network, host files, host ports, added capabilities and external IPs are blocked too.
- **The tenant label must match the namespace.** Requiring just any label would let tenant A label its pods as B.
- **Tenants cannot write Karmada policies.** They deploy workloads, and the platform decides where those run. A tenant with an `OverridePolicy` could rewrite its own quota and network rules on the way to the clusters.
- **Quotas count per cluster.** Each cluster enforces its own, so a tenant with a quota of 4 pods can have 4 on each. Tenant A's quota is large enough for one cluster to hold everything during a failover.
- **Users are simulated.** There is no login system yet. The tests act as members of the groups `tenant-a` and `tenant-b`. On EKS and GKE those groups would come from cloud identities.
- **A third tenant, `demo`,** exists for the phase 5b samples.

Memory after this phase was 4.5 GB: 1.9 GB on `member1` and 2.7 GB on `member2`.

## What the verifier found

**Passed.** It used shared services whose pods were only on the other cluster. The owner got answers every time and the other tenant never did. With throwaway tenants it removed one wall at a time: with only the network policy, calls from the other cluster got through, and with only the authorization policy they did not. It also tried to get around the walls with a pod outside the mesh, a false tenant label, node ports and direct calls to the gateways. None worked.

It found holes in the rules, all closed afterwards and added to the tests:

- **A limit of `0` was accepted.** Kubernetes reads that as no limit, and it does not count towards the quota, so it got around both.
- **Pods could add the `SYS_ADMIN` capability,** which is close to being privileged.
- **Debug containers were not checked.** Only the Roles kept tenants from adding a privileged one.
- **Services could claim external IPs,** which can redirect other people's traffic.

It also found that the isolation test counted a call that was never made as "blocked". It now requires proof that the call was made.
