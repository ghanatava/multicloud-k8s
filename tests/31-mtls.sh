#!/usr/bin/env bash
# Phase 3: Istio reports the traffic as mTLS, and refuses traffic that is not.
source "$(dirname "$0")/lib.sh"
log "Traffic is mTLS"
# Sums a metric of the receiving mesh proxies on a cluster, for traffic to api that matches every pattern
total() { # CLUSTER METRIC PATTERN...
  local c=$1 metric=$2 pod lines p; shift 2
  lines="$(for pod in $(k "$c" -n istio-system get pod -l app=ztunnel -o jsonpath='{.items[*].metadata.name}'); do
    k "$c" get --raw "/api/v1/namespaces/istio-system/pods/$pod:15020/proxy/metrics"; done |
    grep "^$metric" | grep 'reporter="destination"' | grep 'destination_service_name="api"' || true)"
  for p in "$@"; do lines="$(grep -F "$p" <<<"$lines" || true)"; done
  awk '{n += $NF} END {printf "%d", n}' <<<"$lines"
}
# web calls the waypoint on its own cluster, and the waypoint calls api on either one. Check both legs.
waypoint() {
  local pod; pod="$(k member1 -n tenant-a get pod -l gateway.networking.k8s.io/gateway-name=waypoint -o jsonpath='{.items[0].metadata.name}')"
  k member1 get --raw "/api/v1/namespaces/tenant-a/pods/$pod:15020/proxy/stats/prometheus" |
    awk '/^istio_requests_total/ && /source_workload="web"/ && /connection_security_policy="mutual_tls"/ {n += $NF} END {printf "%d", n}'
}
from_web=(istio_tcp_connections_opened_total 'source_workload="waypoint"' 'source_cluster="member1"' 'connection_security_policy="mutual_tls"')
w="$(waypoint)"
k member1 -n tenant-a exec deploy/web -- sh -c 'for i in $(seq 60); do curl -s -m 2 -o /dev/null http://api/api/info; done'
sleep 5
n=$(( $(waypoint) - w ))
if (( n == 60 )); then pass "web to the waypoint: 60 of 60 calls, mutual_tls"; else miss "web to the waypoint: $n of 60 calls over mTLS"; fi
for c in $CLUSTERS; do
  # The waypoint keeps connections open and reuses them, so this is a total and not a difference
  n="$(total "$c" "${from_web[@]}")"
  if (( n > 0 )); then pass "waypoint on member1 to api on $c: $n connections, mutual_tls"; else miss "no mTLS connections from the waypoint arrived on $c"; fi
  # Refused connections are counted as opened too, so look at the data they carried: none
  plain="$(total "$c" istio_tcp_sent_bytes_total 'connection_security_policy="unknown"')"
  if (( plain == 0 )); then pass "$c: nothing was answered in plain text"; else miss "$c: $plain bytes were answered in plain text"; fi

  # A pod outside the mesh has no certificate, so it must not get an answer
  ip="$(k "$c" -n tenant-a get pod -l app=api -o jsonpath='{.items[0].status.podIP}')"
  own="$(k "$c" get --raw /version | jq -r .gitVersion)"
  got="$(run_pod "$c" plain-probe -n default -- sh -c "curl -sk -m 5 https://kubernetes.default/version; curl -s -m 5 http://$ip:9898/api/info || echo refused")"
  if [[ "$got" != *"$own"* ]]; then miss "$c: the probe pod has no working network, so this check means nothing"
  elif [[ "$got" == *refused* ]]; then pass "$c: plain traffic is refused"
  else miss "$c: plain traffic got an answer"; fi
done
finish
