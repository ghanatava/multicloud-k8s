#!/usr/bin/env bash
# Checks tools, versions and free memory. Lists every problem, then exits 1 if any.
source "$(dirname "$0")/lib.sh"

problems=0
bad() { fail "$*"; problems=$((problems + 1)); }

# need NAME HINT
need() {
  command -v "$1" >/dev/null 2>&1 && return 0
  bad "$1 is missing. $2"; return 1
}
# exact NAME WANTED ACTUAL
exact() { if [[ "$3" == "$2" ]]; then ok "$1 $3"; else bad "$1 is ${3:-unknown}, need $2. Run: make tools"; fi; }

log "Tools"
for t in curl jq openssl make tar awk; do need "$t" "Install it with your package manager." && ok "$t"; done
if (( problems )); then echo; echo "$problems problem(s) found. Fix these first, the other checks need them."; exit 1; fi

if need docker "See https://docs.docker.com/engine/install/"; then
  if v="$(docker version --format '{{.Server.Version}}' 2>/dev/null)"; then ok "docker $v"
  else bad "docker is installed but its daemon cannot be reached"; fi
fi
if need helm "See https://helm.sh/docs/intro/install/"; then
  v="$(helm version --template '{{.Version}}' 2>/dev/null || true)"
  if [[ "$(printf '%s\n' "$HELM_MIN_VERSION" "$v" | sort -V | head -1)" == "$HELM_MIN_VERSION" ]]; then ok "helm $v"
  else bad "helm is ${v:-unknown}, need $HELM_MIN_VERSION or newer"; fi
fi
if need kubectl "Run: make tools"; then
  exact kubectl "$KUBERNETES_VERSION" "$(kubectl version --client -o json 2>/dev/null | jq -r .clientVersion.gitVersion)"
fi
if need kind "Run: make tools"; then
  exact kind "$KIND_VERSION" "$(kind version 2>/dev/null | awk '{print $2}')"
fi
if need karmadactl "Run: make tools"; then
  exact karmadactl "$KARMADA_VERSION" "$(karmadactl version 2>/dev/null | grep -o 'GitVersion:"[^"]*"' | cut -d'"' -f2)"
fi
if need istioctl "Run: make tools"; then
  exact istioctl "$ISTIO_VERSION" "$(istioctl version --remote=false --short 2>/dev/null | awk '{print $NF}')"
fi

if [[ "$ENVIRONMENT" == local ]]; then
  log "Machine"
  free_mb="$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)"
  running="$(kind get clusters 2>/dev/null | grep -cE "^(${CLUSTERS// /|})$" || true)"
  if   (( running > 0 )); then ok "$free_mb MB of memory available, with $running cluster(s) already running"
  elif (( free_mb < MIN_FREE_MB ));  then bad "only $free_mb MB of memory available, the system needs about $MIN_FREE_MB MB. Close some apps."
  elif (( free_mb < WANT_FREE_MB )); then warn "$free_mb MB of memory available. $WANT_FREE_MB MB is comfortable for the whole system."
  else ok "$free_mb MB of memory available"; fi
  inst="$(cat /proc/sys/fs/inotify/max_user_instances)"
  if (( inst < MIN_INOTIFY )); then
    bad "fs.inotify.max_user_instances is $inst, need $MIN_INOTIFY. The clusters share this limit with the laptop. Raise it with:"
    echo "        printf 'fs.inotify.max_user_instances=$MIN_INOTIFY\nfs.inotify.max_user_watches=524288\n' | sudo tee /etc/sysctl.d/99-kind.conf && sudo sysctl --system"
  else ok "fs.inotify.max_user_instances is $inst"; fi
fi

echo
if (( problems )); then echo "$problems problem(s) found"; exit 1; fi
echo "All checks passed"
