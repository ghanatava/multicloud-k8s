# Phase 0: Foundation

## What was built

| File | Does |
| --- | --- |
| `scripts/lib.sh` | Shared helpers every script loads |
| `versions.env` | The only place versions are set |
| `environments/local/settings.env` | What differs between local and cloud |
| `scripts/install-tools.sh` (`make tools`) | Downloads pinned tools into `.bin/` and checks their checksums |
| `scripts/check.sh` (`make check`) | Checks tools, versions and free memory |

## What to learn

**Choosing a Kubernetes version.** The version has to satisfy six parties at once: kind, EKS, GKE, Istio, Kyverno and Karmada. The newest release was 1.38 and kind's default was 1.37, but Karmada 1.19's table does not mark 1.37 as tested. 1.36 is the newest one everybody supports.

| | 1.36 |
| --- | --- |
| kind 0.33 | Node image `v1.36.4` |
| EKS | Standard support until 2 August 2027 |
| GKE | In the Rapid, Regular and Stable channels |
| Istio 1.32 | Supports 1.33 to 1.37 |
| Kyverno 1.20 | Supports 1.34 to 1.37 |
| Karmada 1.19 | Tested |

**Pin the client too.** kubectl is only supported one minor version either side of the API server. The laptop had kubectl 1.32, which is four behind.

**Pin images by digest.** A tag can be moved to a different image, a digest cannot. `KIND_NODE_IMAGE` carries both.

## Changes from the plan

- **Tools are installed inside the repo.** The plan only checked for tools. The laptop's kind (0.27) and kubectl (1.32) were too old and two tools were missing, so `make tools` puts the right ones in `.bin/`. Your own copies are untouched.
- **The memory check has two levels.** The 7 GB in the plan was an estimate. After phase 5b the whole system was measured at 5 GB, so the check fails below that and warns below 6.5 GB.
- **MetalLB was added to the pinned versions.** Phase 1 needs a load balancer for kind.

## What the verifier found

**Passed.** It removed each of the 12 tools one at a time, swapped in old versions and stopped the Docker connection. Each time the check failed and named the problem.

It also found smaller problems, fixed afterwards:

- `make tools` trusted a version marker, so it would not replace a wrong binary. It now compares the binary's checksum.
- Without `jq` or `awk` the check printed misleading errors about other tools. It now stops after the basic tools if one is missing.
- `.gitignore` missed `terraform.tfvars`, plan files named `tfplan` and `.kube/`.
