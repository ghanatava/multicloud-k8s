#!/usr/bin/env bash
# Shows how many answers each cluster gave in the last N seconds (default 60).
source "$(dirname "$0")/lib.sh"
k member2 -n tenant-a logs deploy/loadgen --since="${1:-60}s" | awk '
  {for (i = 2; i <= NF; i++) {split($i, a, "="); n[a[1]] += a[2]; all += a[2]}}
  END {if (!all) {print "  no answers yet"; exit 1}
       for (x in n) printf "  %-8s %5d  %3d%%\n", x, n[x], 100 * n[x] / all}' | sort
