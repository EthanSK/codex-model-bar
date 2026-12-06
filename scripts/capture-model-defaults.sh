#!/bin/bash
# Capture only public model IDs, using the app's one snapshot implementation.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$HOME/Applications/Codex Model Bar.app}"
MODE="${2:---capture}"
case "$MODE" in --capture|--bind-maintainer) ;; *) exit 64 ;; esac
BIN="$APP/Contents/MacOS/CodexModelBar"
INFO="$("$BIN" --check-packaged-launch)"
[ "$(printf '%s' "$INFO" | /usr/bin/plutil -extract modelDefaultsExport raw -o - -)" = 1 ] || {
  echo 'Build the current Model Bar before capturing its defaults.' >&2; exit 1;
}
OUTPUT="$ROOT/Resources/model-defaults.json"
STAGE="$(mktemp "$ROOT/Resources/.model-defaults.XXXXXX")"
trap '/bin/rm -f "$STAGE"' EXIT
"$BIN" --export-model-defaults-v1 > "$STAGE"
python3 - "$OUTPUT" "$STAGE" <<'PY'
import json
import os
import re
from pathlib import Path
import sys
target, staged = map(Path, sys.argv[1:])
before = target.read_bytes()
for data in (before, staged.read_bytes()):
    profile = json.loads(data)
    if set(profile) != {'schemaVersion', 'hiddenModelIDs', 'modelOrder'} or profile['schemaVersion'] != 1:
        raise SystemExit('Model defaults changed format; existing source was preserved.')
    for key in ('hiddenModelIDs', 'modelOrder'):
        ids = profile[key]
        if not isinstance(ids, list) or any(not isinstance(i, str) or not re.fullmatch(r'(gpt|claude|gemini)-[A-Za-z0-9.-]+', i) for i in ids) or len(ids) != len(set(ids)):
            raise SystemExit('Model defaults contain invalid IDs; existing source was preserved.')
if target.read_bytes() != before:
    raise SystemExit('Model defaults changed during capture; existing source was preserved.')
os.replace(staged, target)
PY
if [ "$MODE" = --bind-maintainer ]; then
  # Private on this Mac, never part of the bundle/release profile.
  /usr/bin/defaults write com.ethansk.codex-model-bar maintainerModelDefaultsPath "$OUTPUT"
fi
printf 'Captured model choices in %s\n' "$OUTPUT"
