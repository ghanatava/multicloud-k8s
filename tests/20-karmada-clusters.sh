#!/usr/bin/env bash
# Phase 2: Karmada shows both clusters as ready.
source "$(dirname "$0")/lib.sh"
log "Clusters are ready in Karmada"
for c in $CLUSTERS; do
  s="$(k karmada get cluster "$c" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>&1)" || true
  if [[ "$s" == True ]]; then pass "$c"; else miss "$c: $s"; fi
done
finish
