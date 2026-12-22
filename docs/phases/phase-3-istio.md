# Phase 3: Istio ambient mesh

## What was built

| File | Does |
| --- | --- |
| `bootstrap/20-istio.sh` | Makes certificates, installs Istio on both clusters, links them |
| `platform/istio/` | Settings for each part, the east-west gateway, the mTLS rule |
| `workloads/tenant-a/loadgen.yaml` | Calls `api` about 10 times a second from `member2` |
| `scripts/share.sh` | Shows each cluster's share of the answers |
| `tests/30-*.sh` to `tests/32-*.sh` | The phase's checks |

## What to learn

**Ambient has no sidecars.** The older design adds a proxy to every pod. Ambient runs one small proxy per node, called ztunnel, and a network plugin that steers pod traffic through it. With 12 pods here, that is 2 proxies instead of 12. A namespace joins with one label, `istio.io/dataplane-mode: ambient`, and no pod needs a restart.

**How a call crosses clusters:**

1. `web` on `member1` calls `http://api`.
2. ztunnel on `member1` picks one of the `api` replicas. The ones on `member2` appear as a single entry with a weight of 3.
3. For those it sends the call to the east-west gateway of `member2`, on port 15008.
4. The gateway passes it to a local `api` pod, whose ztunnel decrypts it.

**Why the answers also split 70/30.** Karmada placed 7 and 3 replicas, and Istio treats every replica alike. The traffic share follows the replica share without being configured.

**Three things make two clusters one mesh:**

- **A shared root certificate.** Each cluster has its own intermediate, so one can be replaced without touching the other. Without a common root they would refuse each other.
- **A remote secret.** Each control plane gets read access to the other API server, to learn which pods exist there.
- **`istio.io/global: "true"` on the Service.** Services stay private to their cluster unless they carry this label.

**Encrypted is not the same as required.** By default a mesh pod still accepts plain traffic. The `STRICT` rule in `platform/istio/gateway.yaml` refuses it.

**Balancing is per connection.** ztunnel works on connections, not HTTP requests. A client that keeps one connection open stays with one replica, which is why the load generator reconnects every time.

**Later change:** phase 5 put a second proxy, a waypoint, between the callers of `api` and its replicas. The steps above still hold, with the waypoint as the caller in step 2.

## Changes from the plan

- **mTLS is required, not only used.** The plan asked that Istio report the traffic as mTLS. Refusing everything else is what makes the tenant walls in phase 4 hold.
- **A Linux limit had to be raised.** Istio crashed with "too many open files", because both clusters share the laptop's limit of 128 file watchers. It is now 512, set once with `sudo`. `make check` fails if it is too low.
- **Istio's charts moved.** The old addresses refuse downloads, so the script uses `blob.istio.io`, the one in Istio's current docs.

Memory after this phase was 3.7 GB: 1.4 GB on `member1` and 2.3 GB on `member2`.

The label that puts a tenant in the mesh is in `tenants/tenant.yaml`, which arrives with phase 4. For this phase it was set by hand.

## What the verifier found

**Passed.** It made 200 calls from `web` and got 136 answers from `member1` and 64 from `member2`, with none failing. On `member2` it found the calls in Istio's log with `web`'s identity from `member1`. A pod outside the mesh was cut off on both clusters.

Problems it found, fixed afterwards:

- The mTLS test counted traffic from any client, so it did not prove the cross-cluster path. It now counts only calls from `web`, before and after sending them.
- The "plain traffic is refused" test also passed when the network was simply broken. It now checks that the probe can reach something first.
- If the root key was lost and one cluster rebuilt, the script created a second root and then could not continue. It now stops before changing anything.
- The scripts did not notice when a part of an installed tool had been deleted. They now put it back.
