#!/usr/bin/env bash
# Phase 4: Kyverno rejects bad pods in tenant namespaces on both clusters, and accepts good ones.
source "$(dirname "$0")/lib.sh"
log "Kyverno rejects pods that break the rules"
pod() { # LABEL LIMITS EXTRA_CONTAINER EXTRA_SPEC
  cat <<Y
{"apiVersion":"v1","kind":"Pod","metadata":{"name":"rule-test","namespace":"tenant-b","labels":{$1}},
 "spec":{$4 "containers":[{"name":"c","image":"$PROBE_IMAGE",$3 "resources":{$2}}]}}
Y
}
lim='"limits":{"cpu":"50m","memory":"32Mi"}'; lab='"tenant":"b"'
rejected() { # CLUSTER WHAT EXPECTED_POLICY POD
  local out
  if out="$(k "$1" create --dry-run=server -f - <<<"$4" 2>&1)"; then miss "$1: $2 was accepted"
  elif [[ "$out" == *"$3"* ]]; then pass "$1: $2 is rejected by $3"
  else miss "$1: $2 was rejected for another reason: $out"; fi
}
for c in $CLUSTERS; do
  if out="$(k "$c" create --dry-run=server -f - <<<"$(pod "$lab" "$lim" "" "")" 2>&1)"; then pass "$c: a good pod is accepted"; else miss "$c: a good pod was refused: $out"; fi
  rejected "$c" "a privileged pod" tenant-no-host-access "$(pod "$lab" "$lim" '"securityContext":{"privileged":true},' "")"
  rejected "$c" "a pod with a host path" tenant-no-host-access "$(pod "$lab" "$lim" "" '"volumes":[{"name":"h","hostPath":{"path":"/"}}],')"
  rejected "$c" "a pod without limits" tenant-require-limits "$(pod "$lab" "" "" "")"
  rejected "$c" "a pod with limits of 0" tenant-require-limits "$(pod "$lab" '"limits":{"cpu":"0","memory":"0"}' "" "")"
  rejected "$c" "a pod with SYS_ADMIN" tenant-no-host-access "$(pod "$lab" "$lim" '"securityContext":{"capabilities":{"add":["SYS_ADMIN"]}},' "")"
  rejected "$c" "a pod with a host port" tenant-no-host-access "$(pod "$lab" "$lim" '"ports":[{"containerPort":80,"hostPort":80}],' "")"
  rejected "$c" "a privileged init container" tenant-no-host-access "$(pod "$lab" "$lim" "" "\"initContainers\":[{\"name\":\"i\",\"image\":\"$PROBE_IMAGE\",\"securityContext\":{\"privileged\":true},\"resources\":{$lim}}],")"
  rejected "$c" "a Deployment with a privileged pod" tenant-no-host-access "$(pod "$lab" "$lim" '"securityContext":{"privileged":true},' "" |
    jq '{apiVersion: "apps/v1", kind: "Deployment", metadata: {name: "rule-test", namespace: "tenant-b"},
         spec: {selector: {matchLabels: .metadata.labels}, template: {metadata: {labels: .metadata.labels}, spec: .spec}}}')"
  rejected "$c" "a Service with an external IP" tenant-no-external-ips \
    '{"apiVersion":"v1","kind":"Service","metadata":{"name":"rule-test","namespace":"tenant-b"},"spec":{"externalIPs":["192.0.2.1"],"ports":[{"port":80}]}}'
  # Debug containers are added to running pods, which is a separate request
  web="$(k "$c" -n tenant-b get pod -l app=web -o jsonpath='{.items[0].metadata.name}')"
  out="$(k "$c" -n tenant-b patch pod "$web" --subresource=ephemeralcontainers --dry-run=server -p \
    "{\"spec\":{\"ephemeralContainers\":[{\"name\":\"d\",\"image\":\"$PROBE_IMAGE\",\"securityContext\":{\"privileged\":true}}]}}" 2>&1)" || true
  if [[ "$out" == *tenant-no-host-access* ]]; then pass "$c: a privileged debug container is rejected by tenant-no-host-access"; else miss "$c: a privileged debug container: $out"; fi
  rejected "$c" "a pod without the tenant label" tenant-require-label "$(pod "" "$lim" "" "")"
  rejected "$c" "a pod labelled as another tenant" tenant-require-label "$(pod '"tenant":"a"' "$lim" "" "")"
done

# The same through Karmada: it accepts the Deployment, the clusters refuse it and Karmada shows why
trap 'k karmada -n tenant-b delete deploy/rule-test propagationpolicy/rule-test --ignore-not-found >/dev/null' EXIT
k karmada apply -f - >/dev/null <<Y
{"apiVersion":"v1","kind":"List","items":[
 {"apiVersion":"policy.karmada.io/v1alpha1","kind":"PropagationPolicy","metadata":{"name":"rule-test","namespace":"tenant-b"},
  "spec":{"resourceSelectors":[{"apiVersion":"apps/v1","kind":"Deployment","name":"rule-test"}],"placement":{"clusterAffinity":{"clusterNames":["member1","member2"]}}}},
 {"apiVersion":"apps/v1","kind":"Deployment","metadata":{"name":"rule-test","namespace":"tenant-b"},
  "spec":{"replicas":1,"selector":{"matchLabels":{"app":"rule-test"}},"template":{"metadata":{"labels":{"app":"rule-test","tenant":"b"}},
   "spec":{"containers":[{"name":"c","image":"$PROBE_IMAGE","env":[{"name":"X","value":"x"}]}]}}}}]}
Y
refusals() { k karmada -n tenant-b get resourcebinding rule-test-deployment -o json 2>/dev/null | jq -r '[.status.aggregatedStatus[]? | select(.appliedMessage // "" | contains("tenant-require-limits"))] | length'; }
for _ in $(seq 30); do [[ "$(refusals)" == 2 ]] && break; sleep 2; done
if [[ "$(refusals)" == 2 ]]; then pass "through Karmada: both clusters refuse a Deployment without limits"; else miss "through Karmada: refused by $(refusals) clusters"; fi
finish
