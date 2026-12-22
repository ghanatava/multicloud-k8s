#!/usr/bin/env bash
# Shows how much memory the local clusters use against the limit.
source "$(dirname "$0")/lib.sh"
total=0
for c in $CLUSTERS; do
  # anon + kernel memory: page cache is left out because Linux gives it back when needed
  used="$(docker exec "$c-control-plane" awk '/^(anon|kernel) / {s+=$2} END {print int(s/1048576)}' /sys/fs/cgroup/memory.stat)"
  printf '  %-8s %5d MB\n' "$c" "$used"; total=$((total + used))
done
printf '  %-8s %5d MB of %d MB allowed\n' total "$total" "$MAX_MEMORY_MB"
(( total <= MAX_MEMORY_MB ))
