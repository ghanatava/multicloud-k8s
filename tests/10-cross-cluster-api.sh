#!/usr/bin/env bash
# Phase 1: a pod in each cluster can reach the other cluster's API server.
source "$(dirname "$0")/lib.sh"
log "Pods reach the other cluster's API server"
probe() { # FROM TO
  local ca out api="API_INTERNAL_$2"
  # Checking the certificate against the other cluster's own CA proves which cluster answered
  ca="$(k "$2" config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')"
  out="$(run_pod "$1" api-probe -- sh -c "echo $ca | base64 -d > /tmp/ca; curl -sS -m 10 --cacert /tmp/ca ${!api}/readyz 2>&1")" || true
  if [[ "$out" == ok ]]; then pass "$1 -> $2 (${!api})"; else miss "$1 -> $2: $out"; fi
}
probe member1 member2
probe member2 member1
finish
