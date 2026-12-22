#!/usr/bin/env bash
# Phase 3: web on member1 gets answers from api on both clusters.
source "$(dirname "$0")/lib.sh"
log "web on member1 reaches api on both clusters"
out="$(retry 3 2 k member1 -n tenant-a exec deploy/web -- sh -c \
  'for i in $(seq 100); do curl -s -m 2 http://api/api/info; done' | grep -oE '"(member[0-9]+)"' | sort | uniq -c)" || true
for c in $CLUSTERS; do
  n="$(awk -v c="\"$c\"" '$2 == c {print $1}' <<<"$out")"
  if (( ${n:-0} > 0 )); then pass "$c gave $n of 100 answers"; else miss "$c gave no answers"; fi
done
finish
