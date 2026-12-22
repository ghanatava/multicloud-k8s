#!/usr/bin/env bash
# Installs Istio ambient on every cluster and links them into one mesh.
source "$(dirname "$0")/../scripts/lib.sh"
certs="$STATE/certs"; mkdir -p "$certs"; chmod 700 "$certs"
charts=https://blob.istio.io/istio-release/charts

make_root() {
  [[ -f "$certs/root-cert.pem" ]] && return
  (umask 077; openssl req -x509 -newkey rsa:4096 -nodes -sha256 -days 3650 -subj "/O=multicloud-k8s/CN=Root CA" \
    -addext "basicConstraints=critical,CA:true" -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -keyout "$certs/root-key.pem" -out "$certs/root-cert.tmp" 2>/dev/null)
  mv "$certs/root-cert.tmp" "$certs/root-cert.pem"
}
make_intermediate() { # CLUSTER
  local d="$certs/$1"
  [[ -f "$d/cert-chain.pem" ]] && return
  mkdir -p "$d"
  (umask 077; openssl req -newkey rsa:4096 -nodes -sha256 -subj "/O=multicloud-k8s/CN=Intermediate CA $1" \
    -keyout "$d/ca-key.pem" -out "$d/ca.csr" 2>/dev/null)
  openssl x509 -req -sha256 -days 1825 -in "$d/ca.csr" -CA "$certs/root-cert.pem" -CAkey "$certs/root-key.pem" \
    -CAcreateserial -out "$d/ca-cert.pem" -extfile <(printf '%s\n' "basicConstraints=critical,CA:true,pathlen:0" \
    "keyUsage=critical,digitalSignature,keyCertSign,cRLSign" "subjectAltName=DNS:istiod.istio-system.svc") 2>/dev/null
  cat "$d/ca-cert.pem" "$certs/root-cert.pem" > "$d/cert-chain.tmp"; mv "$d/cert-chain.tmp" "$d/cert-chain.pem"
}

log "Mesh certificates"
roots() { for c in $CLUSTERS; do k "$c" -n istio-system get secret cacerts -o jsonpath='{.data.root-cert\.pem}' 2>/dev/null && echo; done | sort -u | grep . || true; }
existing="$(roots)"
if [[ -n "$existing" && ! -f "$certs/root-key.pem" ]]; then
  for c in $CLUSTERS; do
    # Checked before anything is created, so a rerun after the fix is not blocked by a second root
    k "$c" -n istio-system get secret cacerts >/dev/null 2>&1 ||
      die "$c needs a certificate, but the root key in .state/certs is gone. Rebuild with: make local-down local-up"
  done
fi
for c in $CLUSTERS; do
  net="ISTIO_NETWORK_$c"
  k "$c" get ns istio-system >/dev/null 2>&1 || k "$c" create ns istio-system >/dev/null
  k "$c" label ns istio-system "topology.istio.io/network=${!net}" --overwrite >/dev/null
  if ! k "$c" -n istio-system get secret cacerts >/dev/null 2>&1; then
    make_root; make_intermediate "$c"
    k "$c" -n istio-system create secret generic cacerts --from-file="$certs/$c/ca-cert.pem" --from-file="$certs/$c/ca-key.pem" \
      --from-file="$certs/root-cert.pem" --from-file="$certs/$c/cert-chain.pem" >/dev/null
  fi
done
[[ "$(roots | wc -l)" == 1 ]] || die "the clusters have different root certificates, so they cannot trust each other. Rebuild with: make local-down local-up"
ok "one root, one intermediate per cluster"

for c in $CLUSTERS; do
  log "Istio on $c"
  net="ISTIO_NETWORK_$c"; export ISTIO_NETWORK="${!net}" CLUSTER="$c"
  k "$c" apply --server-side --force-conflicts \
    -f "$(cached "https://github.com/kubernetes-sigs/gateway-api/releases/download/$GATEWAY_API_VERSION/experimental-install.yaml")" >/dev/null
  ok "Gateway API $GATEWAY_API_VERSION"
  for pair in istio-base:base:base istiod:istiod:istiod istio-cni:cni:cni ztunnel:ztunnel:ztunnel; do
    IFS=: read -r rel chart values <<<"$pair"
    helm_install "$c" "$rel" istio-system "$charts/$chart-$ISTIO_VERSION.tgz" "$ROOT/platform/istio/$values.yaml"
  done
  render "$ROOT/platform/istio/gateway.yaml" | retry 20 3 k "$c" apply -f - >/dev/null
  k "$c" -n istio-system wait gateway/istio-eastwestgateway --for=condition=Programmed --timeout=300s >/dev/null
  ok "east-west gateway at $(k "$c" -n istio-system get gateway istio-eastwestgateway -o jsonpath='{.status.addresses[0].value}')"
done

log "Linking the clusters"
for from in $CLUSTERS; do for to in $CLUSTERS; do
  [[ "$from" == "$to" ]] && continue
  api="API_INTERNAL_$from"
  istioctl create-remote-secret --kubeconfig "$STATE/kubeconfigs/$from.yaml" --name "$from" --server "${!api}" |
    k "$to" apply -f - >/dev/null
  ok "$to can discover services on $from"
done; done
