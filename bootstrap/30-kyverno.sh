#!/usr/bin/env bash
# Installs Kyverno on every cluster, then sends the tenant rules out through Karmada.
source "$(dirname "$0")/../scripts/lib.sh"
log "Kyverno"
for c in $CLUSTERS; do
  helm_install "$c" kyverno kyverno "https://kyverno.github.io/kyverno/kyverno-$KYVERNO_CHART_VERSION.tgz" "$ROOT/platform/kyverno/values.yaml"
done
copy_crd "$KARMADA_CLUSTER" validatingpolicies.policies.kyverno.io
k karmada apply -f "$ROOT/platform/kyverno/policies.yaml" >/dev/null
for c in $CLUSTERS; do
  retry 60 2 k "$c" get validatingpolicy $(k karmada get validatingpolicy -o jsonpath='{.items[*].metadata.name}') >/dev/null
  ok "rules on $c"
done
