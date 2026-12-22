#!/usr/bin/env bash
# Phase 5: stop member1, check that member2 takes over, bring member1 back and restore the split.
source "$(dirname "$0")/lib.sh"
log "Failover from member1 to member2"
ctl="$ROOT/environments/$ENVIRONMENT/fail-cluster.sh"
report="$STATE/failover-report.txt"
ready() { k "$1" -n tenant-a get deploy api -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true; }
# until_true SECONDS COMMAND...  prints how long it took
until_true() { local t0 max=$1; shift; t0=$(date +%s); while ! "$@"; do (( $(date +%s) - t0 < max )) || return 1; sleep 1; done; echo $(( $(date +%s) - t0 )); }
all_on_2()  { [[ "$(ready member2)" == 10 ]]; }
split_back() { [[ "$(ready member1)" == 7 && "$(ready member2)" == 3 ]]; }
lines() { k member2 -n tenant-a logs deploy/loadgen --since-time="$1"; }
# The load generator is well when its last 10 lines have answers and no errors
well() { lines "$(date -u -d '-15 sec' +%FT%TZ)" | tail -10 | awk '/errors=0$/ {g++} END {exit !(NR >= 8 && g == NR)}'; }
both() { lines "$(date -u -d '-15 sec' +%FT%TZ)" | awk '!/member1=0 /{a=1} !/member2=0 /{b=1} END {exit !(a && b)}'; }

# IDs of everything that protects the tenants on member1. They change if something was deleted and made again.
walls() { { k member1 get validatingpolicy -o json; for t in a b; do k member1 -n "tenant-$t" get networkpolicy,authorizationpolicy,quota,role,rolebinding -o json; done; } |
  jq -r '.items[] | "\(.kind) \(.metadata.namespace) \(.metadata.name) \(.metadata.uid)"' | sort; }
others_back() { [[ "$(k member1 -n tenant-a get deploy web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" == 1 &&
  "$(k member1 -n tenant-b get deploy web -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" == 1 && "$(k member2 -n tenant-b get deploy web -o jsonpath='{.status.readyReplicas}')" == 1 ]]; }

split_back && others_back && well || { miss "the starting point is not healthy, nothing was stopped"; finish; }
trap '"$ctl" start member1' EXIT

walls_before="$(walls)"
start="$(date -u +%FT%TZ)"; t0=$(date +%s)
"$ctl" stop member1; ok "member1 stopped"
if s="$(until_true 400 all_on_2)"; then pass "all 10 api replicas run on member2 after $s s"; else miss "member2 has only $(ready member2) ready api replicas"; fi
if until_true 180 well >/dev/null; then
  lines "$start" | awk '{split($4, e, "="); split($2, a, "="); split($3, b, "="); ok += a[2] + b[2]; bad += e[2]
      if (e[2] > 0) {if (!f) f = $1; l = $1; if (a[2] + b[2] == 0) none++}}
    END {printf "first error to last error: %d s\nseconds with no answer at all: %d\nfailed calls: %d of %d\n", f ? l - f + 1 : 0, none, bad, ok + bad}' > "$report"
  pass "the load generator recovered"; sed 's/^/        /' "$report"
else miss "the load generator still sees errors"; lines "$start" | tail -5; fi

trap - EXIT
back="$(date -u +%FT%TZ)"
"$ctl" start member1
if s="$(until_true 300 k karmada wait cluster/member1 --for=condition=Ready --timeout=1s 2>/dev/null | tail -1)"; then pass "member1 is back and ready in Karmada"; else miss "member1 did not come back"; fi
until_true 60 sh -c "kubectl --kubeconfig '$STATE/kubeconfigs/karmada.yaml' get cluster member1 -o name >/dev/null && ! kubectl --kubeconfig '$STATE/kubeconfigs/karmada.yaml' get cluster member1 -o jsonpath='{.spec.taints}' | grep -q cluster-down" >/dev/null || miss "the taint is still there"
t1=$(date +%s); "$ROOT/scripts/rebalance.sh"
# The old replicas on member1 also start again for a moment. Only count a Deployment made after the return.
fresh() { local t; t="$(k member1 -n tenant-a get deploy api -o jsonpath='{.metadata.creationTimestamp}' 2>/dev/null)"; [[ "$t" > "$back" ]] && split_back; }
if until_true 180 fresh >/dev/null; then pass "7 and 3 again, $(( $(date +%s) - t1 )) s after asking"; else miss "split is $(ready member1) and $(ready member2)"; fi
if until_true 180 others_back >/dev/null; then pass "both tenants' web are back where they belong"; else miss "web did not come back everywhere"; fi
if [[ -n "$walls_before" && "$(walls)" == "$walls_before" ]]; then pass "member1 kept every tenant rule through the failure"; else miss "tenant rules on member1 were removed and recreated"; diff <(echo "$walls_before") <(walls) || true; fi
if until_true 120 both >/dev/null && until_true 60 well >/dev/null; then pass "answers come from both clusters again"; else miss "member1 gives no answers after recovery"; fi
finish
