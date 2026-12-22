#!/usr/bin/env bash
# Hands the test workloads to Karmada and waits until every cluster runs its share.
source "$(dirname "$0")/../scripts/lib.sh"
copy_crd "$KARMADA_CLUSTER" gateways.gateway.networking.k8s.io
copy_crd "$KARMADA_CLUSTER" destinationrules.networking.istio.io
copy_crd "$KARMADA_CLUSTER" virtualservices.networking.istio.io
for t in a b; do
  log "Workloads of tenant $t"
  # Policies first, so nothing is ever scheduled without one
  k karmada apply -f "$ROOT/workloads/tenant-$t/policies.yaml" >/dev/null
  for f in "$ROOT/workloads/tenant-$t"/*.yaml; do
    [[ "$f" == */policies.yaml ]] || render "$f" | k karmada apply -f - >/dev/null
  done
  for d in $(k karmada -n "tenant-$t" get deploy -o name); do
    k karmada -n "tenant-$t" rollout status "$d" --timeout=300s | tail -1
  done
done
