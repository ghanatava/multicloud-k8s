#!/usr/bin/env bash
# Phase 5b: replicas are added on both clusters under load, removed after it, and changed on a schedule.
source "$(dirname "$0")/lib-demo.sh"
log "Autoscaling across clusters"
demo shop; wait_for 180 shop_ready || { miss "shop did not start"; finish; }
cleanup() { k karmada -n $NS delete cronfederatedhpa,federatedhpa --all --ignore-not-found >/dev/null 2>&1
            k karmada -n $NS scale deploy/shop --replicas=4 >/dev/null; stop_load; }
stop_load() { for c in $CLUSTERS; do k "$c" -n $NS delete pod burn --ignore-not-found --wait=false >/dev/null 2>&1; done; }
trap cleanup EXIT

k karmada apply -f "$ROOT/workloads/tenant-demo/autoscaling.yaml" >/dev/null
b1="$(ready_shop member1)"; b2="$(ready_shop member2)"; ok "before load: $b1 and $b2"
for c in $CLUSTERS; do
k "$c" apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: {name: burn, namespace: $NS, labels: {app: burn, tenant: demo}}
spec:
  terminationGracePeriodSeconds: 1
  containers:
    - name: burn
      image: $PROBE_IMAGE
      command: [sh, -c, "for i in 1 2 3 4 5 6; do (while true; do curl -s -m 2 -o /dev/null http://shop/api/info; done) & done; wait"]
      resources: {limits: {cpu: "1", memory: 64Mi}}
Y
done
grown() { [[ "$(ready_shop member1)" -gt "$b1" && "$(ready_shop member2)" -gt "$b2" ]]; }
if wait_for 300 grown; then pass "under load: $(ready_shop member1) and $(ready_shop member2)"
else miss "no growth on both: $(ready_shop member1) and $(ready_shop member2)"; k karmada -n $NS describe federatedhpa shop | tail -12; fi
stop_load
shrunk() { [[ "$(total_shop)" == 4 ]]; }
if wait_for 420 shrunk; then pass "after load: $(ready_shop member1) and $(ready_shop member2)"; else miss "still $(total_shop) replicas"; fi

k karmada -n $NS delete federatedhpa shop >/dev/null
at="$(date -u -d '+2 min' '+%M %H')"
k karmada apply -f - >/dev/null <<Y
apiVersion: autoscaling.karmada.io/v1alpha1
kind: CronFederatedHPA
metadata: {name: shop, namespace: $NS}
spec:
  scaleTargetRef: {apiVersion: apps/v1, kind: Deployment, name: shop}
  rules:
    - {name: up, schedule: "$at * * *", targetReplicas: 6, timeZone: UTC}
Y
six() { [[ "$(total_shop)" == 6 ]]; }
early=no; six && early=yes
if wait_for 200 six && [[ $early == no ]]; then pass "schedule \"$at\" UTC changed 4 to 6 at $(date -u +%H:%M:%S)"; else miss "the schedule did not change the replicas: $(total_shop)"; fi
finish
