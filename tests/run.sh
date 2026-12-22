#!/usr/bin/env bash
# Runs every test, or those whose names start with the given numbers:  run.sh 3 40
source "$(dirname "$0")/../scripts/lib.sh"
failed=(); count=0; t0=$SECONDS
(( $# )) || set -- ""
for want in "$@"; do
  for t in "$ROOT"/tests/"$want"*.sh; do
    [[ "$(basename "$t")" =~ ^[0-9] ]] || continue
    count=$((count + 1))
    "$t" </dev/null || failed+=("$(basename "$t")")
  done
done
echo
(( count )) || die "no test matches"
if (( ${#failed[@]} )); then echo "${#failed[@]} of $count tests failed: ${failed[*]}"; exit 1; fi
echo "All $count tests passed in $(( (SECONDS - t0) / 60 )) min $(( (SECONDS - t0) % 60 )) s"
