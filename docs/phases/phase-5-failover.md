# Phase 5: Failover

## What was built

| File | Does |
| --- | --- |
| `platform/karmada/failover.yaml` | Taints a cluster that stops answering, and removes the taint when it returns |
| `workloads/tenant-a/resilience.yaml` | Notices failing replicas and retries elsewhere |
| `environments/local/fail-cluster.sh` | Stops or starts a kind cluster |
| `scripts/rebalance.sh` | Restores the 70/30 split after a recovery |
| `tests/50-failover.sh` | The whole exercise, from failure to recovery |

## Results

`member1` was stopped while the load generator made about 10 calls a second from `member2`.

| | Before failure detection | With it |
| --- | --- | --- |
| All 10 `api` replicas on `member2` | after 69 s | after 62 to 78 s |
| Failed calls | about half, and it never stopped | 0 of 712 in the last run |
| Longest interruption | did not recover | none |

After `member1` returned, the split was 7 and 3 again 38 seconds after running `scripts/rebalance.sh`. Most of that is Karmada removing the old replicas first.

## What to learn

**There are two failovers, and they are separate.** Karmada moves the replicas. Istio decides where calls go. The first run showed what happens with only one: Karmada had all 10 replicas on `member2` after 69 seconds, and half the calls still failed minutes later.

**Why Istio kept calling a dead cluster.** Each control plane learns the other cluster's replicas from the other API server. When that server is gone, no message arrives saying the replicas are gone too, so the last known list stays in use.

**The fix has two parts.** A waypoint, a proxy in front of `api`, handles both:

- **Outlier detection** takes an endpoint out after one failed call, then tries it again later. That is also how `member1` gets traffic again after it recovers.
- **Retries with a short limit.** A dead cluster does not refuse calls, it leaves them hanging. Each attempt gets 300 ms and then another replica is tried, so the caller never sees the failure. This has two costs. A read that always takes longer than 300 ms would always fail. Writes are not repeated, because the first attempt may have worked, so a write can still fail.

This works in under a second. Karmada needs over a minute. The mesh keeps the service answering, and Karmada restores its capacity.

**Where Karmada's minute goes.** It waits 30 seconds or more before it believes a cluster is down, so that a short hiccup does not move everything. Then it taints the cluster, removes the workloads and starts pods.

**Failover has to be allowed in four places:** the `Failover` feature gate, the controller's eviction flag, the webhook flag that permits such taints, and `failover` in the workload's own policy. Moving workloads is disruptive, so Karmada makes you ask for it.

**Karmada does not move replicas back by itself.** After a recovery everything keeps running where it is. A `WorkloadRebalancer` asks for a fresh placement.

## Changes from the plan

- **A waypoint was added.** The plan expected the load generator to recover once the replicas had moved. It did not. The waypoint uses about 30 MB on each cluster.
- **Tenant rules and Kyverno rules stay on a failed cluster.** The taint removed everything from `member1`, including network policies, quotas and authorization rules. When it came back, tenants had no walls until Karmada put them back. These policies now tolerate the taint, and the test compares them before and after.
- **`web` stays assigned to `member1`.** It may only run there, so there is nowhere to move it. Evicting it only delayed its return by 10 minutes.
- **The webhook flag is patched in,** because Karmada's chart has no setting for it.

Tenant B's `web` has no waypoint, and it shows. In the verifier's run 36 of 145 calls to it failed, until `member1` was back. Adding one costs about 30 MB on each cluster and needs a second copy of `resilience.yaml`.

## What the verifier found

**Passed.** It ran two outages of its own with its own client and lost 0 of 5,104 calls. The longest gap between answers was 0.43 seconds. It confirmed that Karmada moved the replicas because of the taint, that every tenant rule kept its ID, and that tenant B still could not reach tenant A through the new waypoint.

Problems it found, fixed afterwards:

- **The restore time was wrong.** The test said "7 and 3 again" after 1 second, because `member1` restarts its old replicas for a moment before Karmada deletes them. The script now waits for that, and the test only counts new ones.
- Rerunning the Karmada script did a needless upgrade each time.
- Retries also applied to writes, which could have run them twice.
- The failure script would have stopped `member2`, where Karmada runs.
