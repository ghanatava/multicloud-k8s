#!/usr/bin/env bash
# Installs everything on two clusters that already exist. Knows nothing about how they were made.
#   run.sh                                   uses the kubeconfigs in .state/kubeconfigs
#   run.sh MEMBER1_KUBECONFIG MEMBER2_KUBECONFIG
# Safe to run again: finished steps are skipped, and interrupted ones are completed.
source "$(dirname "$0")/../scripts/lib.sh"
if (( $# )); then
  [[ $# == 2 ]] || die "give two kubeconfigs, or none"
  mkdir -p "$STATE/kubeconfigs"
  for c in $CLUSTERS; do
    (umask 077; kubectl --kubeconfig "$1" config view --raw --flatten --minify > "$STATE/kubeconfigs/$c.yaml.tmp")
    mv "$STATE/kubeconfigs/$c.yaml.tmp" "$STATE/kubeconfigs/$c.yaml"; shift
  done
fi
for c in $CLUSTERS; do k "$c" get --raw /readyz >/dev/null || die "cannot reach $c"; done
for step in "$ROOT"/bootstrap/[0-9]*.sh; do "$step"; done
log "Everything is installed"
