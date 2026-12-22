#!/usr/bin/env bash
# Phase 4: tenants cannot reach each other, within a cluster or across, by name or by address.
source "$(dirname "$0")/lib.sh"
log "Tenants cannot reach each other"
# ask CLUSTER FROM_TENANT FROM_DEPLOYMENT URL TIMES -> the clusters that answered, or "broken" if the calls were never made
ask() {
  local out
  out="$(retry 3 2 k "$1" -n "tenant-$2" exec "deploy/$3" -- sh -c \
    "for i in \$(seq $5); do curl -s -m 2 $4/api/info; done; echo; echo ran")" || true
  [[ "$out" == *ran* && "$4" != http://:* ]] || { echo broken; return; }
  grep -oE '"member[0-9]+"' <<<"$out" | tr -d '"' | sort | uniq -c || true
}
both() { [[ "$1" == *member1* && "$1" == *member2* ]]; }

# First prove the services do answer their own tenant from both clusters. Otherwise silence proves nothing.
for c in $CLUSTERS; do
  if both "$(ask "$c" b web http://web 40)"; then pass "$c: B reaches its own web on both clusters"; else miss "$c: B cannot reach its own web on both clusters"; fi
done
declare -A from=([member1]=web [member2]=loadgen)
for c in $CLUSTERS; do
  if both "$(ask "$c" a "${from[$c]}" http://api 40)"; then pass "$c: A reaches its own api on both clusters"; else miss "$c: A cannot reach its own api on both clusters"; fi
done

# try CLUSTER FROM_TENANT FROM_DEPLOYMENT URL WHAT
try() { local got; got="$(ask "$1" "$2" "$3" "$4" 10)"; if [[ -z "$got" ]]; then pass "$1: $5 is blocked"; else miss "$1: $5 got answers: $got"; fi; }
for c in $CLUSTERS; do
  a="${from[$c]}"
  # These names cover both clusters, because both services are shared
  try "$c" a "$a" http://web.tenant-b "A to B by name"
  try "$c" b web http://api.tenant-a "B to A by name"
  try "$c" a "$a" "http://$(k "$c" -n tenant-b get pod -l app=web -o jsonpath='{.items[0].status.podIP}'):9898" "A to a B pod's address"
  try "$c" b web "http://$(k "$c" -n tenant-a get pod -l app=api -o jsonpath='{.items[0].status.podIP}'):9898" "B to an A pod's address"
done

# Across clusters only: a shared service whose pods are all on the other cluster
only_on() { # TENANT CLUSTER APP
  for c in $CLUSTERS; do
    local app=nothing; [[ "$c" == "$2" ]] && app="$3"
    k "$c" apply -f - >/dev/null <<Y
{"apiVersion":"v1","kind":"Service","metadata":{"name":"remote-test","namespace":"tenant-$1","labels":{"istio.io/global":"true"}},
 "spec":{"selector":{"app":"$app"},"ports":[{"name":"http","port":80,"targetPort":9898}]}}
Y
  done
}
trap 'for c in $CLUSTERS; do for t in a b; do k "$c" -n tenant-$t delete svc remote-test --ignore-not-found >/dev/null; done; done' EXIT
only_on a member2 api; only_on b member2 web; sleep 5
if [[ "$(ask member1 a web http://remote-test 5)" == *member2* ]]; then pass "member1 to member2: A reaches A"; else miss "member1 to member2: A cannot reach A"; fi
if [[ "$(ask member1 b web http://remote-test 5)" == *member2* ]]; then pass "member1 to member2: B reaches B"; else miss "member1 to member2: B cannot reach B"; fi
try member1 a web http://remote-test.tenant-b "A to B on member2 only"
try member1 b web http://remote-test.tenant-a "B to A on member2 only"
finish
