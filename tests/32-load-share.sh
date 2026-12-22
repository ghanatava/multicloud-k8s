#!/usr/bin/env bash
# Phase 3: the load generator reports the share of answers from each cluster.
source "$(dirname "$0")/lib.sh"
log "Load generator reports each cluster's share"
if out="$("$ROOT/scripts/share.sh" 60)"; then echo "$out"; else miss "$out"; finish; fi
for c in $CLUSTERS; do
  if awk -v c="$c" '$1 == c && $2 > 0 {f = 1} END {exit !f}' <<<"$out"; then pass "$c answers"; else miss "$c gives no answers"; fi
done
finish
