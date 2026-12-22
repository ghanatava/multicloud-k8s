#!/usr/bin/env bash
# Phase 2: every answer names the cluster that served it.
source "$(dirname "$0")/lib.sh"
log "Answers name their cluster"
for c in $CLUSTERS; do
  pods="$(k "$c" -n tenant-a get pod -l app=api --field-selector=status.phase=Running -o name)" || true
  [[ -n "$pods" ]] || miss "$c: no api pods found"
  for pod in $pods; do
    # Ask each pod from inside itself, so the answer can only come from this cluster
    got="$(retry 3 1 k "$c" -n tenant-a exec "$pod" -- curl -sS -m 5 http://localhost:9898/api/info | jq -r .message)" || true
    if [[ "$got" == "$c" ]]; then pass "$c ${pod#pod/} says $got"; else miss "$c ${pod#pod/} says '$got'"; fi
  done
done
finish
