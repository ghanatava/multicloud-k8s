# Helpers for tests. Source this, do not run it.
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"
PROBE_IMAGE="ghcr.io/stefanprodan/podinfo:$PODINFO_VERSION"   # has curl in it
FAILED=0
pass()  { ok "$*"; }
miss()  { fail "$*"; FAILED=1; }
finish() { exit "$FAILED"; }

# run_pod CLUSTER NAME [-n NAMESPACE] -- COMMAND...
# Runs a short-lived pod and prints its logs. Avoids "kubectl run -i", whose attach can fail on a busy node.
run_pod() {
  local c=$1 n=$2 flags=(); shift 2
  while [[ "$1" != -- ]]; do flags+=("$1"); shift; done; shift
  k "$c" "${flags[@]}" delete pod "$n" --ignore-not-found --wait >/dev/null
  k "$c" run "$n" "${flags[@]}" --image="$PROBE_IMAGE" --restart=Never --command -- "$@" >/dev/null
  for _ in $(seq 180); do
    case "$(k "$c" "${flags[@]}" get pod "$n" -o jsonpath='{.status.phase}')" in Succeeded|Failed) break ;; esac
    sleep 1
  done
  k "$c" "${flags[@]}" logs "$n"
  k "$c" "${flags[@]}" delete pod "$n" --wait=false >/dev/null
}
