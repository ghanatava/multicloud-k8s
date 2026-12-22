#!/usr/bin/env bash
# Phase 5b: rolling update and rollback without lost calls, config and secrets that follow, disruption budget.
source "$(dirname "$0")/lib-demo.sh"
log "Rolling update, config and disruption budget"
demo shop; wait_for 180 shop_ready || { miss "shop did not start"; finish; }
in_pod() { k "$1" -n $NS exec deploy/shop -- "${@:2}" 2>/dev/null; }

for c in $CLUSTERS; do
  if [[ "$(in_pod "$c" cat /config/greeting)" == hello && -n "$(in_pod "$c" cat /secret/token)" ]]; then pass "$c: ConfigMap and Secret arrived"; else miss "$c: ConfigMap or Secret missing"; fi
done
new="hello-$(date +%s)"
k karmada -n $NS patch cm shop --type=merge -p "{\"data\":{\"greeting\":\"$new\"}}" >/dev/null
k karmada -n $NS patch secret shop --type=merge -p "{\"stringData\":{\"token\":\"$new\"}}" >/dev/null
for c in $CLUSTERS; do
  changed() { [[ "$(in_pod "$c" cat /config/greeting)" == "$new" && "$(in_pod "$c" cat /secret/token)" == "$new" ]]; }
  if wait_for 150 changed; then pass "$c: changed values of both reached the pod"; else miss "$c: the pod still has an old value"; fi
done

calls() { k member2 -n $NS logs calls 2>/dev/null; }
versions() { for c in $CLUSTERS; do k "$c" -n $NS get pods -l app=shop -o json | jq -r '.items[] | select(.metadata.deletionTimestamp == null) | .spec.containers[0].env[0].value'; done | sort -u | tr '\n' ' '; }
k member2 -n $NS delete pod calls --ignore-not-found --wait >/dev/null
k member2 apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: calls, namespace: $NS, labels: {app: calls, tenant: demo}}
spec:
  terminationGracePeriodSeconds: 1
  containers:
    - name: calls
      image: $PROBE_IMAGE
      command: [sh, -c, "while true; do curl -s -m 3 http://shop/api/info | grep -oE '\"message\": *\"v[0-9]\"' || echo FAILED; sleep 0.05; done"]
      resources: {limits: {cpu: 200m, memory: 32Mi}}
Y
trap 'k member2 -n $NS delete pod calls --ignore-not-found --wait=false >/dev/null; demo shop' EXIT
k member2 -n $NS wait pod/calls --for=condition=Ready --timeout=60s >/dev/null; sleep 3
set_version() { k karmada -n $NS set env deploy/shop "PODINFO_UI_MESSAGE=$1" >/dev/null; }
all_are() { [[ "$(versions)" == "$1 " ]] && shop_ready; }
set_version v2; if wait_for 240 all_are v2; then pass "every pod on both clusters runs v2"; else miss "versions running: $(versions)"; fi
# Karmada keeps no history of its own, so a rollback is applying the earlier version again
set_version v1; if wait_for 240 all_are v1; then pass "every pod is back on v1"; else miss "versions running: $(versions)"; fi
sleep 3
all="$(calls)"
bad="$(grep -c FAILED <<<"$all" || true)"; good="$(grep -c message <<<"$all" || true)"; v2="$(grep -c '"v2"' <<<"$all" || true)"
if (( bad == 0 && good > 50 && v2 > 0 )); then pass "$good calls during both changes, $v2 answered by v2, none failed"; else miss "$bad of $((good + bad)) calls failed, $v2 answered by v2"; fi

# With at least 1 kept per cluster, member1 can lose one of its 3 replicas and member2 cannot lose its only one
evict() {
  local pod; pod="$(k "$1" -n $NS get pod -l app=shop -o jsonpath='{.items[0].metadata.name}')"
  k "$1" create --raw "/api/v1/namespaces/$NS/pods/$pod/eviction" -f - 2>&1 <<<"{\"apiVersion\":\"policy/v1\",\"kind\":\"Eviction\",\"metadata\":{\"name\":\"$pod\",\"namespace\":\"$NS\"},\"deleteOptions\":{\"dryRun\":[\"All\"]}}" || true
}
wait_for 60 shop_ready || true
out="$(evict member1)"; if [[ "$out" == *Success* ]]; then pass "member1: an eviction within the budget is allowed"; else miss "member1: eviction said: $out"; fi
out="$(evict member2)"; if [[ "$out" == *"disruption budget"* ]]; then pass "member2: an eviction that breaks the budget is blocked"; else miss "member2: eviction said: $out"; fi
finish
