#!/usr/bin/env bash
# Phase 5b: Job, CronJob, StatefulSet with a volume, DaemonSet, and logs and exec through Karmada.
source "$(dirname "$0")/lib-demo.sh"
log "Jobs, storage, DaemonSets, logs and exec"
k karmada -n $NS delete job/count cronjob/tick --ignore-not-found --wait >/dev/null
for c in $CLUSTERS; do k "$c" -n $NS wait --for=delete job/count cronjob/tick --timeout=60s >/dev/null 2>&1 || true; done
trap 'k karmada -n $NS delete cronjob tick --ignore-not-found >/dev/null' EXIT
demo batch; demo stateful

if k karmada -n $NS wait job/count --for=condition=Complete --timeout=180s >/dev/null; then pass "Karmada shows the Job complete: $(k karmada -n $NS get job count -o jsonpath='{.status.succeeded}') of 10"; else miss "the Job did not complete"; fi
split="$(for c in $CLUSTERS; do k "$c" -n $NS get job count -o jsonpath='{.status.succeeded}'; echo -n ' '; done)"
if [[ "$split" == "7 3 " ]]; then pass "completions divided 7 and 3"; else miss "completions divided: $split"; fi

for c in $CLUSTERS; do
  fired() { [[ -n "$(k "$c" -n $NS get cronjob tick -o jsonpath='{.status.lastSuccessfulTime}' 2>/dev/null)" ]]; }
  if wait_for 150 fired; then pass "$c: the CronJob fired"; else miss "$c: the CronJob did not fire"; fi

  k "$c" -n $NS rollout status statefulset/store daemonset/agent --timeout=180s >/dev/null 2>&1 || { k "$c" -n $NS rollout status statefulset/store --timeout=180s >/dev/null; k "$c" -n $NS rollout status daemonset/agent --timeout=180s >/dev/null; }
  word="kept-$RANDOM"; uid="$(k "$c" -n $NS get pod store-0 -o jsonpath='{.metadata.uid}')"
  k "$c" -n $NS exec store-0 -- sh -c "echo $word > /data/note"
  k "$c" -n $NS delete pod store-0 --wait >/dev/null
  back() { [[ "$(k "$c" -n $NS get pod store-0 -o jsonpath='{.metadata.uid}' 2>/dev/null)" != "$uid" ]] && k "$c" -n $NS wait pod/store-0 --for=condition=Ready --timeout=2s >/dev/null 2>&1; }
  wait_for 120 back || true
  if [[ "$(k "$c" -n $NS exec store-0 -- cat /data/note)" == "$word" ]]; then pass "$c: a new StatefulSet pod found the old data"; else miss "$c: the data is gone"; fi

  nodes="$(k "$c" get nodes -o name | wc -l)"; got="$(k "$c" -n $NS get ds agent -o jsonpath='{.status.numberReady}')"
  if [[ "$got" == "$nodes" ]]; then pass "$c: the DaemonSet runs on $got of $nodes nodes"; else miss "$c: DaemonSet on ${got:-0} of $nodes nodes"; fi

  via=(--context "$c-via-karmada" -n $NS)
  if [[ -n "$(k karmada "${via[@]}" logs store-0 2>/dev/null)" ]]; then pass "$c: logs through Karmada"; else miss "$c: no logs through Karmada"; fi
  if [[ "$(k karmada "${via[@]}" exec store-0 -- cat /data/note 2>/dev/null)" == "$word" ]]; then pass "$c: exec through Karmada"; else miss "$c: no exec through Karmada"; fi
done
finish
