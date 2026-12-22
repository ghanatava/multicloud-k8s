#!/usr/bin/env bash
# Creates the two kind clusters with load balancer support. Safe to run again.
# This is the only part of the local copy that knows about kind.
source "$(dirname "$0")/../../scripts/lib.sh"
mkdir -p "$STATE/kubeconfigs"

# healthy CLUSTER SECONDS  "kubectl wait" gives up at once while the API server is still starting, so keep asking
healthy() {
  local end=$((SECONDS + $2))
  until k "$1" wait node --all --for=condition=Ready --timeout=5s >/dev/null 2>&1 &&
        k "$1" get storageclass standard >/dev/null 2>&1; do
    (( SECONDS < end )) || return 1; sleep 2
  done
}

write_kubeconfig() {
  local f="$STATE/kubeconfigs/$1.yaml"
  (umask 077; kind get kubeconfig --name "$1" > "$f.tmp") || return 1
  KUBECONFIG="$f.tmp" kubectl config rename-context "kind-$1" "$1" >/dev/null
  mv "$f.tmp" "$f"
}

create() {
  touch "$STATE/$1.creating"
  kind create cluster --name "$1" --image "$KIND_NODE_IMAGE" --wait 180s \
    --config "$ROOT/environments/local/kind-$1.yaml" --kubeconfig "$STATE/kubeconfigs/.kind-$1.tmp"
  rm -f "$STATE/kubeconfigs/.kind-$1.tmp"
}

existing="$(kind get clusters 2>/dev/null)" || die "cannot list kind clusters. Is Docker running?"

for c in $CLUSTERS; do
  log "Cluster $c"
  if [[ -f "$STATE/$c.creating" ]]; then
    # Only a cluster this script never finished creating is ever deleted here
    warn "creation was interrupted earlier, starting over"
    kind delete cluster --name "$c" --kubeconfig "$STATE/kubeconfigs/$c.yaml"
    create "$c"
  elif grep -qx "$c" <<<"$existing"; then
    docker start "$c-control-plane" >/dev/null
    ok "already exists"
  else
    create "$c"
  fi
  write_kubeconfig "$c" || die "cannot read the kubeconfig of $c"
  healthy "$c" 180 || die "$c is not healthy. Look at it, or start over with: make local-down"
  rm -f "$STATE/$c.creating"
  mem="NODE_MEMORY_${c}"
  docker update --memory "${!mem}" --memory-swap "${!mem}" --cpus "$NODE_CPUS" "$c-control-plane" >/dev/null
  ok "limited to ${!mem} of memory and $NODE_CPUS CPUs"
done

# MetalLB hands out addresses from the top of the Docker network both clusters share
prefix="$(docker network inspect kind | jq -r '.[0].IPAM.Config[].Subnet' | grep -v : | cut -d. -f1,2)"
[[ -n "$prefix" ]] || die "cannot find the IPv4 range of the kind network"
[[ "$(docker network inspect kind | jq -r '.[0].IPAM.Config[].Subnet' | grep -v :)" == */16 ]] || die "the kind network is not a /16, so the address ranges below would be wrong"
start=10
for c in $CLUSTERS; do
  log "Load balancer on $c"
  k "$c" apply -f "$(cached "https://raw.githubusercontent.com/metallb/metallb/$METALLB_VERSION/config/manifests/metallb-native.yaml")" >/dev/null
  k "$c" -n metallb-system rollout status deploy/controller ds/speaker --timeout=300s >/dev/null
  # The webhook needs a moment after the controller is ready
  retry 30 2 k "$c" apply -f - >/dev/null <<Y
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata: {name: docker, namespace: metallb-system}
spec:
  addresses: ["$prefix.255.$start-$prefix.255.$((start + 39))"]
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata: {name: docker, namespace: metallb-system}
spec:
  ipAddressPools: [docker]
Y
  ok "$prefix.255.$start to $prefix.255.$((start + 39))"
  start=$((start + 40))
done
