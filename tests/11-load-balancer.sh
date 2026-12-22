#!/usr/bin/env bash
# Phase 1: a LoadBalancer service gets an address and answers in both clusters.
source "$(dirname "$0")/lib.sh"
log "LoadBalancer services get an address"
ns=test-lb
cleanup() { for c in $CLUSTERS; do k "$c" delete ns $ns --ignore-not-found --wait=false >/dev/null; done; }
trap cleanup EXIT
for c in $CLUSTERS; do
  k "$c" wait --for=delete ns/$ns --timeout=90s >/dev/null 2>&1 || true
  k "$c" create ns $ns >/dev/null
  k "$c" -n $ns create deploy lb --image="$PROBE_IMAGE" >/dev/null
  k "$c" -n $ns expose deploy lb --type=LoadBalancer --port=80 --target-port=9898 >/dev/null
  k "$c" -n $ns rollout status deploy/lb --timeout=180s >/dev/null
  addr=""
  for _ in $(seq 60); do
    addr="$(k "$c" -n $ns get svc lb -o jsonpath='{.status.loadBalancer.ingress[0].ip}{.status.loadBalancer.ingress[0].hostname}')"
    [[ -n "$addr" ]] && break; sleep 2
  done
  if [[ -z "$addr" ]]; then miss "$c: no address"
  elif curl -fsS -m 5 --retry 20 --retry-delay 3 --retry-all-errors "http://$addr/healthz" >/dev/null 2>&1; then pass "$c: $addr answers"
  else miss "$c: $addr does not answer"; fi
done
finish
