#!/usr/bin/env bash
# Stops or restarts one kind cluster:  fail-cluster.sh stop|start CLUSTER
source "$(dirname "$0")/../../scripts/lib.sh"
[[ "$2" != "$KARMADA_CLUSTER" ]] || die "$2 runs Karmada, so nothing would be left to do the failover"
case "$1" in
  stop)  docker stop -t 5 "$2-control-plane" >/dev/null ;;
  start) docker start "$2-control-plane" >/dev/null
         # Limits survive a restart, but the kubeconfig's port may not
         "$ROOT/environments/local/up.sh" >/dev/null ;;
  *) die "use stop or start" ;;
esac
