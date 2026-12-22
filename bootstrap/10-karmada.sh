#!/usr/bin/env bash
# Installs Karmada on one cluster and joins every cluster to it, including that one.
source "$(dirname "$0")/../scripts/lib.sh"
host="$KARMADA_CLUSTER"; ns=karmada-system
chart="https://github.com/karmada-io/karmada/releases/download/$KARMADA_VERSION/karmada-chart-$KARMADA_VERSION.tgz"

log "Karmada on $host"
helm_install "$host" karmada "$ns" "$chart" "$ROOT/platform/karmada/values.yaml"

# The webhook refuses policies with NoExecute taints unless this flag is set, and the chart has no setting for it
flag=--allow-no-execute-taint-policy=true
if ! k "$host" -n $ns get deploy karmada-webhook -o jsonpath='{.spec.template.spec.containers[0].command}' | grep -q -- "$flag"; then
  k "$host" -n $ns patch deploy karmada-webhook --type=json \
    -p "[{\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/command/-\",\"value\":\"$flag\"}]" >/dev/null
fi
k "$host" -n $ns rollout status deploy/karmada-webhook --timeout=180s >/dev/null

# The kubeconfig in the cluster uses an address only pods can look up. Point a copy at the
# load balancer, and keep checking the certificate against the original name.
for _ in $(seq 60); do
  addr="$(k "$host" -n $ns get svc karmada-apiserver -o jsonpath='{.status.loadBalancer.ingress[0].ip}{.status.loadBalancer.ingress[0].hostname}')"
  [[ -n "$addr" ]] && break; sleep 5
done
[[ -n "$addr" ]] || die "the Karmada API server got no load balancer address"
f="$STATE/kubeconfigs/karmada.yaml"
(umask 077; k "$host" -n $ns get secret karmada-kubeconfig -o jsonpath='{.data.kubeconfig}' | base64 -d > "$f.tmp")
kubectl --kubeconfig "$f.tmp" config set-cluster karmada-apiserver \
  --server="https://$addr:5443" --tls-server-name="karmada-apiserver.$ns.svc" >/dev/null
kubectl --kubeconfig "$f.tmp" config rename-context karmada-apiserver karmada >/dev/null
# One more context per cluster that goes through Karmada, for logs and exec in its pods.
# "karmadactl logs" cannot do this here: it drops the server name set above and then distrusts the certificate.
ca="$(mktemp)"
kubectl --kubeconfig "$f.tmp" config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$ca"
for c in $CLUSTERS; do
  kubectl --kubeconfig "$f.tmp" config set-cluster "$c" --embed-certs --certificate-authority="$ca" --tls-server-name="karmada-apiserver.$ns.svc" \
    --server="https://$addr:5443/apis/cluster.karmada.io/v1alpha1/clusters/$c/proxy" >/dev/null
  kubectl --kubeconfig "$f.tmp" config set-context "$c-via-karmada" --cluster="$c" --user=karmada-apiserver >/dev/null
done
rm -f "$ca"
mv "$f.tmp" "$f"
retry 60 2 k karmada get --raw /readyz >/dev/null
ok "API server at $addr"

log "Joining clusters"
for c in $CLUSTERS; do
  # A rebuilt cluster has a new ID, and Karmada's saved login for the old one no longer works
  was="$(k karmada get cluster "$c" -o jsonpath='{.spec.id}' 2>/dev/null || true)"
  if [[ -n "$was" && "$was" != "$(k "$c" get ns kube-system -o jsonpath='{.metadata.uid}')" ]]; then
    warn "$c was rebuilt, joining it again"
    karmadactl unjoin "$c" --kubeconfig "$f" --force --wait 60s >/dev/null
  fi
  if [[ "$(k karmada get cluster "$c" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" == True ]]; then
    ok "$c already joined"; continue
  fi
  k karmada get cluster "$c" >/dev/null 2>&1 ||
    karmadactl join "$c" --kubeconfig "$f" --cluster-kubeconfig "$STATE/kubeconfigs/$c.yaml" >/dev/null
  # Joining records the address this machine uses. Karmada itself needs one that works from inside.
  api="API_INTERNAL_$c"
  k karmada patch cluster "$c" --type=merge -p "{\"spec\":{\"apiEndpoint\":\"${!api}\"}}" >/dev/null
  k karmada wait cluster "$c" --for=condition=Ready --timeout=180s >/dev/null
  ok "$c joined"
done

# Taint a cluster that stops answering, which makes Karmada move its workloads
retry 30 2 k karmada apply -f "$ROOT/platform/karmada/failover.yaml" >/dev/null
ok "failover policy"
