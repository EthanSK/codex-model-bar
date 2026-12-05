#!/bin/bash
# Build the per-architecture bridge payloads sealed into the signed app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DESTINATION="${1:?usage: package-claude-bridge.sh resources architecture scratch}"
ARCHITECTURE="${2:?missing architecture}"
SCRATCH="${3:?missing packaging scratch}"
REVISION="$(cat "$ROOT/Resources/claude-bridge-revision")"
[[ "$REVISION" =~ ^[a-f0-9]{40}$ ]]
NODE_VERSION=22.23.5
mkdir -p "$SCRATCH" "$DESTINATION"
STAGE="$(mktemp -d "$SCRATCH/claude-package.XXXXXX")"
trap '/bin/rm -rf -- "$STAGE"' EXIT
BRIDGE="$STAGE/bridge"
mkdir "$BRIDGE"

# Normal releases fetch the exact public Git object. Local development can
# provide that same object before it has been published.
if [ -n "${CODEX_MODEL_BAR_BRIDGE_REPO:-}" ]; then
  git -C "$CODEX_MODEL_BAR_BRIDGE_REPO" archive "$REVISION" | tar -xf - -C "$BRIDGE"
else
  /usr/bin/curl --fail --silent --show-error --location --retry 2 \
    "https://codeload.github.com/EthanSK/claude-in-codex/tar.gz/$REVISION" -o "$STAGE/bridge.tar.gz"
  /usr/bin/tar -xzf "$STAGE/bridge.tar.gz" --strip-components=1 -C "$BRIDGE"
fi
npm ci --prefix "$BRIDGE" --omit=dev --ignore-scripts --no-audit --no-fund --cache "$SCRATCH/npm-cache"

package_architecture() {
  local app_arch="$1" node_arch="$2" checksum="$3"
  local archive="node-v$NODE_VERSION-darwin-$node_arch.tar.xz"
  local node="$STAGE/node-v$NODE_VERSION-darwin-$node_arch"
  local payload="$STAGE/$app_arch"
  /usr/bin/curl --fail --silent --show-error --location --retry 2 \
    "https://nodejs.org/dist/v$NODE_VERSION/$archive" -o "$STAGE/$archive"
  printf '%s  %s\n' "$checksum" "$STAGE/$archive" | /usr/bin/shasum -a 256 -c -
  /usr/bin/tar -xf "$STAGE/$archive" -C "$STAGE" "${node##*/}/bin/node" "${node##*/}/LICENSE"
  /usr/bin/codesign --verify --strict "$node/bin/node"
  mkdir -p "$payload/node/bin" "$payload/bridge/scripts"
  cp "$node/bin/node" "$payload/node/bin/"
  cp "$node/LICENSE" "$payload/node/"
  cp "$BRIDGE/LICENSE" "$BRIDGE/package.json" "$payload/bridge/"
  cp -R "$BRIDGE/src" "$BRIDGE/node_modules" "$payload/bridge/"
  cp "$BRIDGE/scripts/install.sh" "$BRIDGE/scripts/uninstall.sh" "$BRIDGE/scripts/configure-route.js" "$payload/bridge/scripts/"
  printf '%s-node%s-%s\n' "$REVISION" "$NODE_VERSION" "$app_arch" > "$payload/revision"
  /usr/bin/ditto -c -k "$payload" "$DESTINATION/claude-bridge-$app_arch.zip"
}

case "$ARCHITECTURE" in
  arm64|universal) package_architecture arm64 arm64 d0c68c321161bb2c6483efea9a343010dea8e5e7f60d73c6a7eba140016d662f ;;
esac
case "$ARCHITECTURE" in
  x86_64|universal) package_architecture x86_64 x64 d68bf234a07781141dfca61ae4461c24560f70bd53223d76a41529eb02e8554e ;;
esac
