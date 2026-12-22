# Phase notes

One file per phase. Each has the same parts: what was built, what there is to learn, what changed from the plan in [epic.md](../../epic.md), and what the verifier found.

The verifier is a separate Claude agent, started fresh for each phase. It gets the "Done when" list and runs its own checks instead of trusting the builder's.

| Phase | Notes |
| --- | --- |
| 0 | [Foundation](phase-0-foundation.md) |
| 1 | [Two kind clusters](phase-1-kind-clusters.md) |
| 2 | [Karmada and scheduling](phase-2-karmada.md) |
| 3 | [Istio ambient mesh](phase-3-istio.md) |
| 4 | [Kyverno and tenants](phase-4-tenants.md) |
| 5 | [Failover](phase-5-failover.md) |
| 5b | [Autoscaling and standard features](phase-5b-autoscaling-and-features.md) |
| 6 | [One-command bootstrap](phase-6-one-command.md), paused |
