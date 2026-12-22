#!/usr/bin/env bash
# Installs metrics-server where the cluster does not bring one. Autoscaling reads from it.
source "$(dirname "$0")/../scripts/lib.sh"
log "Metrics"
for c in ${METRICS_SERVER_CLUSTERS:-}; do
  awk -v extra="${METRICS_SERVER_ARGS:-}" '{print} extra && /^ *- args:/ {match($0, /^ */); printf "%*s- %s\n", RLENGTH + 2, "", extra}' "$(cached "https://github.com/kubernetes-sigs/metrics-server/releases/download/$METRICS_SERVER_VERSION/components.yaml")" |
    k "$c" apply -f - >/dev/null
  k "$c" -n kube-system rollout status deploy/metrics-server --timeout=180s >/dev/null
  ok "metrics-server on $c"
done
