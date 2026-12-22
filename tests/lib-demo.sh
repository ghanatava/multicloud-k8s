# Sets up the demo tenant for the phase 5b tests. Source this, do not run it.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
NS=tenant-demo
demo() { # FILE  applies one of the files in workloads/tenant-demo
  k karmada apply -f "$ROOT/workloads/tenant-demo/policies.yaml" >/dev/null
  render "$ROOT/workloads/tenant-demo/$1.yaml" | k karmada apply -f - >/dev/null
}
ready_shop() { k "$1" -n $NS get deploy shop -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true; }
# wait_for SECONDS COMMAND...
wait_for() { local end=$(( $(date +%s) + $1 )); shift; until "$@"; do (( $(date +%s) < end )) || return 1; sleep 2; done; }
shop_ready() { k karmada -n $NS rollout status deploy/shop --timeout=5s >/dev/null 2>&1 && [[ "$(ready_shop member1)" -ge 1 && "$(ready_shop member2)" -ge 1 ]]; }
total_shop() { echo $(( $(ready_shop member1 | grep . || echo 0) + $(ready_shop member2 | grep . || echo 0) )); }
