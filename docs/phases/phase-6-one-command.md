# Phase 6: One-command local bootstrap

> **Paused on 2026-12-22, not finished.** The clusters were deleted. Everything below can be rebuilt with `make local-up`.

## Where it stands

| Done when | State |
| --- | --- |
| `make local-up` then `make test` passes from a clean start | **Not yet.** The best clean run passed 16 of 17 tests. The cause is fixed, but no full run has passed since |
| A second `make local-up` changes nothing and still passes | **Half.** It took 18 seconds and no workload, pod or policy changed. The tests after it passed 15 of 17, with the cause fixed since |
| An interrupted bootstrap finishes when run again | **Works in my own run.** It was interrupted at eight points, and the ninth run finished. The tests after it were stopped partway, with the first nine passing |
| The verifier has checked the phase | **Not started** |

The scripts themselves are written: `make local-up`, `make local-down`, `make test`, and `bootstrap/run.sh`, which also accepts two kubeconfigs and knows nothing about kind.

## How to resume

1. Run `make check`. If it says a system limit is too low, it prints the command to fix it.
2. Run `make local-up`. A full build took 12 minutes.
3. Run `make test`. Allow about 20 minutes, and all 17 tests should pass.
4. Run `make local-up` again, then `make test` again.
5. Have the verifier check the phase, including an interruption of its own.

## What to learn so far

**Rebuilding from nothing finds what reruns hide.** Each test passed on its own. Running all of them in order, on new clusters, found three problems:

- **The rebalance script had a fixed list of workloads.** The failover test moved `shop` as well, and nothing moved it back, so the next two tests failed. The script now finds every Deployment with divided replicas by itself.
- **An interrupted Karmada install could not be repeated.** Its setup Job is a Helm hook, which Helm does not remove on uninstall. The leftover Job blocked every new attempt. The install helper now removes hooks before starting over.
- **The autoscaling test had only just enough load.** It now has more load and a lower CPU target.
