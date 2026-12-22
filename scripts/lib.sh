# Shared helpers. Source this, do not run it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/.bin"
STATE="$ROOT/.state"
ENVIRONMENT="${ENVIRONMENT:-local}"
export PATH="$BIN:$PATH"

set -a
# shellcheck disable=SC1091
source "$ROOT/versions.env"
# shellcheck disable=SC1090
source "$ROOT/environments/$ENVIRONMENT/settings.env"
set +a

log()  { printf '\033[1m==> %s\033[0m\n' "$*"; }
ok()   { printf '  ok    %s\n' "$*"; }
warn() { printf '  warn  %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*"; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

# k CLUSTER ARGS...  runs kubectl against member1, member2 or karmada
k() { local c=$1; shift; kubectl --kubeconfig "$STATE/kubeconfigs/$c.yaml" "$@"; }

# retry TIMES DELAY COMMAND...  Input is only read, and replayed on each try, for commands with "-f -"
retry() {
  local times=$1 delay=$2 input="" out err n; shift 2
  [[ " $* " != *" -f - "* ]] || input="$(cat)"
  err="$(mktemp)"
  for ((n = 1; n <= times; n++)); do
    if out="$("$@" 2>"$err" <<<"$input")"; then rm -f "$err"; printf '%s\n' "$out"; return 0; fi
    sleep "$delay"
  done
  cat "$err" >&2; rm -f "$err"; return 1
}

# render FILE...  fills in ${NAME} from versions.env and settings.env. Fails on an unset name.
render() {
  local text name
  text="$(cat "$@")"
  for name in $(grep -oE '\$\{[A-Za-z0-9_]+\}' <<<"$text" | tr -d '${}' | sort -u); do
    [[ -n "${!name:-}" ]] || die "render: $name is not set (in $*)"
    text="${text//"\${$name}"/"${!name}"}"
  done
  printf '%s\n' "$text"
}

# cached URL  downloads a file once, keeps it in .cache and prints its path
cached() {
  local f; f="$ROOT/.cache/$(sha256sum <<<"$1" | cut -c1-12)-$(basename "$1")"
  if [[ ! -s "$f" ]]; then
    mkdir -p "$ROOT/.cache"
    curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 -o "$f.$$" "$1" || die "cannot download $1"
    mv "$f.$$" "$f"
  fi
  printf '%s\n' "$f"
}

# helm_install CLUSTER RELEASE NAMESPACE CHART VALUES_FILE [helm args]
# Does nothing when the same chart, values and arguments are already deployed.
helm_install() {
  local c=$1 rel=$2 ns=$3 chart=$4 values=$5 hash state history missing rendered; shift 5
  local h=(helm --kubeconfig "$STATE/kubeconfigs/$c.yaml" -n "$ns")
  rendered="$(render "$values")"
  hash="inputs:$(printf '%s\n' "$chart" "$rendered" "$@" | sha256sum | cut -c1-16)"
  history="$("${h[@]}" history "$rel" -o json 2>/dev/null || echo '[]')"
  state="$(jq -r 'if . == [] then "none" else .[-1] | "\(.status) \(.description)" end' <<<"$history")"
  if [[ "$state" == "deployed $hash" ]]; then
    # Finished Jobs may clean themselves up, so a missing one is fine
    missing="$({ "${h[@]}" get manifest "$rel" | k "$c" -n "$ns" get -f - 2>&1 >/dev/null || true; } | grep NotFound | grep -v 'jobs.batch' || true)"
    if [[ -z "$missing" ]]; then ok "$rel on $c is up to date"; return; fi
    warn "something from $rel on $c was deleted, putting it back"
  fi
  if [[ "$state" != none ]] && jq -e 'all(.[]; .status != "deployed" and .status != "superseded")' <<<"$history" >/dev/null; then
    # No revision ever worked, so there is nothing to lose
    warn "$rel on $c was left half installed, starting over"
    # Setup Jobs are not part of what uninstall removes, and a leftover one blocks the next install
    "${h[@]}" get hooks "$rel" | k "$c" -n "$ns" delete --ignore-not-found --wait --timeout=120s -f - >/dev/null 2>&1 || true
    "${h[@]}" uninstall "$rel" --no-hooks --wait >/dev/null 2>&1 || true
  elif [[ "$state" == pending-* ]]; then
    warn "$rel on $c was interrupted during an upgrade, rolling back first"
    "${h[@]}" rollback "$rel" --wait >/dev/null
  fi
  chart="$(cached "$chart")"
  "${h[@]}" upgrade --install "$rel" "$chart" --create-namespace -f <(printf '%s\n' "$rendered") \
    --description "$hash" --wait --timeout 10m "$@" >/dev/null || die "helm could not install $rel on $c"
  ok "$rel installed on $c"
}

# copy_crd CLUSTER NAME  teaches Karmada a resource type that already exists on a cluster
copy_crd() {
  k "$1" get crd "$2" -o json | jq '{apiVersion, kind, metadata: {name: .metadata.name, annotations: ((.metadata.annotations // {}) | with_entries(select(.key == "api-approved.kubernetes.io")))}, spec: (.spec | del(.conversion))}' |
    k karmada apply --server-side --force-conflicts -f - >/dev/null
  k karmada wait crd "$2" --for=condition=Established --timeout=60s >/dev/null
}
