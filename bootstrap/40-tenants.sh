#!/usr/bin/env bash
# Creates every tenant described in tenants/*.env through Karmada.
source "$(dirname "$0")/../scripts/lib.sh"
log "Tenants"
copy_crd "$KARMADA_CLUSTER" authorizationpolicies.security.istio.io
for f in "$ROOT"/tenants/*.env; do
  set -a; source "$f"; set +a
  render "$ROOT/tenants/tenant.yaml" | k karmada apply -f - >/dev/null
  for c in $CLUSTERS; do
    retry 60 2 k "$c" -n "tenant-$TENANT" get role/tenant rolebinding/tenant quota/tenant networkpolicy/tenant authorizationpolicy/tenant authorizationpolicy/tenant-waypoint >/dev/null
    ok "tenant $TENANT on $c"
  done
done
