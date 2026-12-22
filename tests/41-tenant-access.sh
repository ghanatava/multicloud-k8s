#!/usr/bin/env bash
# Phase 4: a tenant's user can work in their own namespace and sees nothing of the other tenant.
source "$(dirname "$0")/lib.sh"
log "Tenant users only see their own namespace"
can() { k "$1" auth can-i "$4" "${5%/*}" $([[ "$5" == */* ]] && echo "--subresource=${5#*/}") -n "tenant-$3" --as "user-$2" --as-group "tenant-$2" --as-group system:authenticated 2>/dev/null | head -1; }
# Tenants deploy through Karmada, so its API needs the same walls as the clusters
for c in $CLUSTERS karmada; do
  for pair in a:b b:a; do
    me="${pair%:*}"; other="${pair#*:}"; bad=""
    [[ "$(can "$c" "$me" "$me" create deployments.apps)" == yes ]] || bad+=" cannot-deploy-in-own"
    for v in "get pods" "list secrets" "list configmaps" "create deployments.apps" "create pods/exec" "delete services"; do
      read -r verb res <<<"$v"
      [[ "$(can "$c" "$me" "$other" "$verb" "$res")" == no ]] || bad+=" can-$verb-$res-of-$other"
    done
    # Nor may they loosen their own limits
    for v in "update resourcequotas" "delete networkpolicies.networking.k8s.io" "delete authorizationpolicies.security.istio.io" "create rolebindings.rbac.authorization.k8s.io" "update namespaces"; do
      read -r verb res <<<"$v"
      [[ "$(can "$c" "$me" "$me" "$verb" "$res")" == no ]] || bad+=" can-$verb-own-$res"
    done
    if [[ -z "$bad" ]]; then pass "$c: user of $me"; else miss "$c: user of $me:$bad"; fi
  done
  # And one real request, not just a question
  out="$(k "$c" -n tenant-b get secrets,deployments --as user-a --as-group tenant-a 2>&1)" && miss "$c: A listed B's resources"
  if [[ "$out" == *Forbidden* || "$out" == *forbidden* ]]; then pass "$c: A listing B's resources is forbidden"; else miss "$c: $out"; fi
done
finish
