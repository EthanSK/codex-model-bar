#!/bin/bash
# Read setup status on request, then install only from the signed app's payload.
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
BASE="$HOME/Library/Application Support/Codex Model Bar"
COMPLETE="$BASE/claude-setup-complete"
PLIST="$HOME/Library/LaunchAgents/com.codex-claude-bridge.plist"
RESOURCES="$(cd "$(dirname "$0")" && pwd)"
MODE="${1:---inspect}"

existing_setup() {
  [ ! -e "$PLIST" ] && [ ! -L "$PLIST" ] || return 0
  /bin/launchctl print "gui/$(/usr/bin/id -u)/com.codex-claude-bridge" >/dev/null 2>&1
}

if existing_setup; then exit 10; fi
CLAUDE="$(command -v claude || true)"
[ -x "$CLAUDE" ] || exit 11
# Keep sign-in in the native tool and check only its method and status. Neither
# account identifiers nor credentials are needed, copied or written to the log.
AUTH="$("$CLAUDE" auth status --json 2>/dev/null)" || exit 12
[ "$(printf '%s' "$AUTH" | /usr/bin/plutil -extract loggedIn raw -o - -)" = true ] || exit 12
[ "$(printf '%s' "$AUTH" | /usr/bin/plutil -extract authMethod raw -o - -)" = claude.ai ] || exit 12
unset AUTH

ARCH="$(/usr/bin/uname -m)"
ARCHIVE="$RESOURCES/claude-bridge-$ARCH.zip"
[ -f "$ARCHIVE" ] || exit 13
[ "$MODE" = --install ] || exit 14

PARENT="$BASE/Claude Bridge"
mkdir -p "$PARENT"
LOCK="$BASE/claude-setup.lock"
if ! /usr/bin/shlock -p "$$" -f "$LOCK"; then exit 15; fi
STAGE=""
cleanup() {
  [ -z "$STAGE" ] || /bin/rm -rf -- "$STAGE"
  /bin/rm "$LOCK"
}
trap cleanup EXIT
if existing_setup; then exit 10; fi

# The long-lived LaunchAgent uses this bundle-independent path, so replacing
# Model Bar with Sparkle cannot remove the runtime from under a running turn.
STAGE="$(mktemp -d "$PARENT/.staging.XXXXXX")"
/usr/bin/ditto -x -k "$ARCHIVE" "$STAGE"
IDENTITY="$(cat "$STAGE/revision")"
[[ "$IDENTITY" =~ ^[a-f0-9]{40}-node[0-9.]+-(arm64|x86_64)$ ]]
TARGET="$PARENT/$IDENTITY"
if [ ! -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
  mv "$STAGE" "$TARGET"
  STAGE=""
else
  # A retry can reuse only the exact archive content from a previous setup.
  [ ! -L "$TARGET" ] && /usr/bin/diff -qr "$STAGE" "$TARGET" >/dev/null
fi
"$TARGET/node/bin/node" --version >/dev/null
/bin/bash "$TARGET/bridge/scripts/install.sh" --packaged "$TARGET/node/bin/node" "$CLAUDE" >&2
printf '%s\n' "$IDENTITY" > "$COMPLETE"
