#!/usr/bin/env bash
# Restores the split the policy asks for. Karmada never moves healthy replicas on its own,
# so after a failed cluster returns everything stays where it was moved to until this is run.
source "$(dirname "$0")/lib.sh"
# A cluster that was down comes back with its old replicas, which Karmada then deletes. Wait for that,
# or the new placement would be counted before the old one is gone.
leaving() { k karmada get works -A -o json | jq '[.items[] | select(.metadata.deletionTimestamp != null)] | length'; }
for _ in $(seq 90); do [[ "$(leaving)" == 0 ]] && break; sleep 2; done
[[ "$(leaving)" == 0 ]] || warn "Karmada is still removing old replicas, so the split may take longer"
# Every Deployment whose policy divides its replicas. Jobs are left out, because moving one would run work twice.
workloads="$(k karmada get resourcebinding -A -o json | jq -c '[.items[]
  | select(.spec.resource.kind == "Deployment" and .spec.placement.replicaScheduling.replicaSchedulingType == "Divided")
  | .spec.resource | {apiVersion, kind, name, namespace}]')"
[[ "$workloads" != "[]" ]] || { ok "no split workloads"; exit 0; }
name="rebalance-$(date +%s)"
k karmada create -f - >/dev/null <<Y
apiVersion: apps.karmada.io/v1alpha1
kind: WorkloadRebalancer
metadata: {name: $name}
spec:
  ttlSecondsAfterFinished: 600
  workloads: $workloads
Y
ok "asked Karmada to place the split workloads again ($name)"
