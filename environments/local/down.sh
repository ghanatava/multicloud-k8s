#!/usr/bin/env bash
# Deletes the two kind clusters and the files made for them.
source "$(dirname "$0")/../../scripts/lib.sh"
for c in $CLUSTERS; do kind delete cluster --name "$c" --kubeconfig "$STATE/kubeconfigs/$c.yaml"; done
rm -rf "$STATE"
