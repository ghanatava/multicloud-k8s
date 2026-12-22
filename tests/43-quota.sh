#!/usr/bin/env bash
# Phase 4: a deployment over quota does not get its extra pods.
source "$(dirname "$0")/lib.sh"
log "Quota stops extra pods"
max="$(sed -n "s/^QUOTA_PODS=//p" "$ROOT/tenants/b.env")"   # counted per cluster
restore() { k karmada -n tenant-b scale deploy/web --replicas=2 >/dev/null; k karmada -n tenant-b rollout status deploy/web --timeout=120s >/dev/null; }
trap restore EXIT
k karmada -n tenant-b scale deploy/web --replicas=$((max * 4)) >/dev/null
for c in $CLUSTERS; do
  retry 30 2 sh -c "[ \"\$(kubectl --kubeconfig $STATE/kubeconfigs/$c.yaml -n tenant-b get deploy web -o jsonpath='{.spec.replicas}')\" = $((max * 2)) ]" || true
done
sleep 15
for c in $CLUSTERS; do
  n="$(k "$c" -n tenant-b get pods -o json | jq '.items | length')"
  why="$(k "$c" -n tenant-b get deploy web -o jsonpath='{.status.conditions[?(@.type=="ReplicaFailure")].message}')"
  if (( n <= max && n > 0 )) && [[ "$why" == *"exceeded quota"* ]]; then pass "$c: $((max * 2)) asked for, $n running, \"exceeded quota\""
  else miss "$c: $n pods, reason: ${why:-none}"; fi
done
finish
