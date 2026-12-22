#!/usr/bin/env bash
# Downloads the pinned command line tools into .bin and checks their checksums.
# Nothing outside this repo changes. Safe to run again.
source "$(dirname "$0")/lib.sh"

[[ "$(uname -s)-$(uname -m)" == Linux-x86_64 ]] || die "only Linux x86_64 is supported"
mkdir -p "$BIN"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }

# get NAME VERSION URL CHECKSUM_URL  (archives are unpacked)
get() {
  local name=$1 version=$2 url=$3 sum_url=$4 want got
  # The marker holds the version and the binary's own checksum, so a swapped binary is replaced
  if [[ -x "$BIN/$name" && "$(cat "$BIN/.$name.version" 2>/dev/null)" == "$version $(sha256sum < "$BIN/$name")" ]]; then
    ok "$name $version already installed"; return
  fi
  fetch "$url" "$tmp/$name.download"
  fetch "$sum_url" "$tmp/$name.sum"
  want="$(awk '{print $1; exit}' "$tmp/$name.sum")"
  got="$(sha256sum "$tmp/$name.download" | awk '{print $1}')"
  [[ -n "$want" && "$want" == "$got" ]] || die "$name: checksum does not match"
  case "$url" in
    *.tgz|*.tar.gz) mkdir -p "$tmp/$name.d"; tar -xzf "$tmp/$name.download" -C "$tmp/$name.d"
                    install -m 0755 "$tmp/$name.d/$name" "$BIN/$name" ;;
    *)              install -m 0755 "$tmp/$name.download" "$BIN/$name" ;;
  esac
  echo "$version $(sha256sum < "$BIN/$name")" > "$BIN/.$name.version"
  ok "$name $version installed"
}

log "Installing tools into .bin"
u="https://dl.k8s.io/release/$KUBERNETES_VERSION/bin/linux/amd64/kubectl"
get kubectl "$KUBERNETES_VERSION" "$u" "$u.sha256"
u="https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-linux-amd64"
get kind "$KIND_VERSION" "$u" "$u.sha256sum"
u="https://github.com/karmada-io/karmada/releases/download/$KARMADA_VERSION/karmadactl-linux-amd64.tgz"
get karmadactl "$KARMADA_VERSION" "$u" "$u.sha256"
u="https://github.com/istio/istio/releases/download/$ISTIO_VERSION/istioctl-$ISTIO_VERSION-linux-amd64.tar.gz"
get istioctl "$ISTIO_VERSION" "$u" "$u.sha256"
