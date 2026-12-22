#!/usr/bin/env bash
# Phase 2: api is split 70/30, web runs only on member1. Counts real pods on each cluster.
source "$(dirname "$0")/lib.sh"
log "Replicas are where the policies say"
running() { k "$1" -n tenant-a get pods -l "app=$2" -o json | jq '[.items[] | select(.metadata.deletionTimestamp == null) | select(any(.status.conditions[]?; .type == "Ready" and .status == "True"))] | length'; }
expect() { local n; n="$(running "$1" "$2")"; if [[ "$n" == "$3" ]]; then pass "$2 on $1: $n"; else miss "$2 on $1: $n, expected $3"; fi; }
expect member1 api 7
expect member2 api 3
expect member1 web 1
expect member2 web 0
finish
