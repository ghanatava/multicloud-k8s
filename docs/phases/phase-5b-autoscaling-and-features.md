# Phase 5b: Autoscaling and standard features

This phase was added after the plan was agreed. It checks that ordinary Kubernetes features keep working when workloads go through Karmada, and that they scale across both clusters.

## What was built

| File | Does |
| --- | --- |
| `bootstrap/15-metrics.sh` | Installs metrics-server, which measures CPU and memory |
| `tenants/demo.env` | A third tenant for the samples, with the same rules as A and B |
| `workloads/tenant-demo/shop.yaml` | A service with config, a secret and a disruption budget |
| `workloads/tenant-demo/autoscaling.yaml` | The `FederatedHPA` for `shop` |
| `workloads/tenant-demo/batch.yaml`, `stateful.yaml` | Job, CronJob, StatefulSet, DaemonSet |
| `platform/karmada/values.yaml` | Turns on the metrics adapter and dependency propagation |
| `tests/60-*.sh` to `tests/62-*.sh` | The phase's checks. They also deploy the samples |

## Results

| Moment | `member1` | `member2` |
| --- | --- | --- |
| Before load | 3 | 1 |
| Under load | 5 | 2 |
| After load | 3 | 1 |

The numbers under load depend on how much load there is. In the verifier's own run it reached 7 and 3.

A schedule changed the total from 4 to 6 within two seconds of its set time. Every call during a rolling update and a rollback succeeded, about 250 in each run.

## What to learn

**How each kind of object behaves through Karmada:**

| Object | Across two clusters |
| --- | --- |
| Deployment, Job | Can be divided. 10 job completions became 7 and 3 |
| Service, CronJob, DaemonSet, disruption budget | Copied whole. A CronJob therefore runs once on **each** cluster |
| StatefulSet | Copied, each with its own volume. Data is not shared. Karmada adds up the ready pods, so it shows 2/1 |
| ConfigMap, Secret | Follow the workload that uses them, if `propagateDeps` is on |

**One autoscaler for both clusters.** An ordinary autoscaler on each member would fight with Karmada over the replica count. `FederatedHPA` runs in Karmada instead: it reads the average CPU from both clusters, changes the total, and the placement policy divides the new total 70/30. The path is metrics-server on each member, Karmada's metrics adapter, `FederatedHPA`, Deployment, policy.

**Scaling by schedule** uses `CronFederatedHPA`. It suits load you can predict, and it does not need metrics.

**Karmada keeps no rollout history.** ReplicaSets exist only on the members, so `kubectl rollout undo` has nothing to go back to. A rollback means applying the earlier version again, which is one more reason to keep manifests in git.

**Zero lost calls takes three settings:** `maxUnavailable: 0`, a readiness probe, and a short `preStop` sleep, so that a pod keeps answering until everyone has stopped sending to it.

**A changed ConfigMap takes a while.** Karmada passes it on at once, but the node refreshes mounted files about once a minute. Environment variables from a ConfigMap never refresh without a restart.

**A disruption budget only stops evictions,** such as draining a node. It does not stop a rolling update or a failover. It also counts per cluster.

**Looking into pods through Karmada.** The `karmada` kubeconfig has a context for each cluster:

```bash
.bin/kubectl --kubeconfig .state/kubeconfigs/karmada.yaml --context member1-via-karmada -n tenant-demo logs store-0
```

## Changes from the plan

- **This whole phase is new.** It has the number 5b so that the cloud phases keep theirs.
- **`karmadactl logs` and `exec` are not used.** They ignore a setting this kubeconfig needs and then reject the certificate. The contexts above do the same job with plain `kubectl`.
- **Adding nodes automatically is left out.** kind has a fixed node, so it can only be tested in the cloud.

Memory with everything running was 5.0 GB: 1.9 GB on `member1` and 3.1 GB on `member2`.

## What the verifier found

**Passed, all 10 checks.** With its own load it saw 3 and 1 replicas grow to 7 and 3 and shrink again. Its scheduled change happened within 2 seconds. Its clients on both clusters made 701 calls during a rolling update and a rollback, and none failed. It also opened an interactive shell through Karmada.

It suggested stronger tests, which were added:

- Load now comes from both clusters. One source was only just enough to trigger scaling on both.
- The disruption budget now allows one eviction and blocks the next. Before, it blocked everything, which proves less.
- The Secret is changed too, not only the ConfigMap.
