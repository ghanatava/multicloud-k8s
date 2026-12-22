#!/usr/bin/env bash
# Phase 1 and 5b: the local system fits the memory limit.
source "$(dirname "$0")/lib.sh"
[[ "$ENVIRONMENT" == local ]] || exit 0
log "Memory"
if "$ROOT/scripts/memory.sh"; then pass "within the limit"; else miss "over the limit"; fi
finish
