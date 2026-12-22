# Phase 2: Karmada and scheduling

## What was built

| File | Does |
| --- | --- |
| `platform/karmada/values.yaml` | Karmada's settings |
| `bootstrap/10-karmada.sh` | Installs Karmada on `member2` and joins both clusters |
| `workloads/tenant-a/podinfo.yaml` | `web` and `api` |
| `workloads/tenant-a/policies.yaml` | Where they run |
| `bootstrap/50-workloads.sh` | Hands the workload to Karmada |
| `tests/20-*.sh` to `tests/22-*.sh` | The phase's checks |

To look around, use the `karmada` kubeconfig the way you use a cluster:

```bash
.bin/kubectl --kubeconfig .state/kubeconfigs/karmada.yaml get clusters,resourcebindings -A
```

## What to learn

**Karmada is a second Kubernetes API with no nodes.** It has its own API server and etcd, running as pods on `member2`. You apply an ordinary Deployment to it and no pod starts there. Its controllers copy the Deployment to the member clusters, and those start the pods.

**What happens to a Deployment:**

1. You apply a Deployment and a `PropagationPolicy` that selects it.
2. Karmada creates a `ResourceBinding`, which records the clusters chosen and the replicas for each.
3. For each cluster it creates a `Work`: the exact manifest to apply there, after overrides.
4. The member runs it, and the status is added back up. `kubectl get deploy` against Karmada shows the total across clusters.

**Dividing or duplicating.** `api` uses `Divided` with weights 7 and 3, so 10 replicas become 7 and 3. A Service is copied whole to each cluster, because it has no replicas to divide. Weights only come out exact when the total allows it: 5 replicas cannot be split 70/30.

**Overrides change the copy, not the original.** The `OverridePolicy` replaces one environment variable per cluster, so podinfo's answer says `member1` or `member2`. Region settings or image registries would be handled the same way.

**A service name is still local.** Until phase 3, `http://api` on `member1` reaches only the 7 replicas there. Karmada places workloads, it does not connect them.

**Joining the cluster Karmada runs on is allowed.** `member2` is both the host and an ordinary member, and Karmada does not treat it specially.

## Changes from the plan

- **The workload starts in the `tenant-a` namespace.** The plan was to deploy it somewhere and move it in phase 4. Starting in the right place avoids doing it twice.
- **10 `api` replicas.** The plan did not give a number. 10 is the smallest that splits 70/30 exactly.
- **Karmada's database uses a volume.** The chart's default is a folder on the node, which would be lost on GKE if the pod moved to another node.
- **All of the chart's images are pinned in `versions.env`.** The chart uses `latest` for two helper images. One of them, kubectl, now comes from `alpine/k8s`, because the original has no versioned tags.
- **Two extra settings for phase 5b are already on:** the metrics adapter, and copying ConfigMaps and Secrets along with workloads.
- **The API address is corrected after joining.** `karmadactl join` records the address the laptop uses (`127.0.0.1`), which means nothing to a pod. The script replaces it with the address from phase 1.

Memory after this phase was 2.4 GB: 0.8 GB on `member1` and 1.6 GB on `member2`, where Karmada runs.

## What the verifier found

**Passed.** It counted 7 and 3 ready pods itself. To prove the policy causes the split, it deployed its own test workload with weights 1:3, got 1 and 3 pods, switched to 3:1 and got 3 and 1. Without a policy, nothing reached a cluster. All 11 podinfo pods named the cluster they were on.

Problems it found, fixed afterwards:

- A failed Helm upgrade would have led the script to uninstall a working Karmada. It now only uninstalls something that never worked.
- Three Karmada images came from the chart instead of `versions.env`.
- One test passed when it found no pods at all.
- A helper could hang forever when run without a terminal.
- A rebuilt cluster would not have been joined again.
