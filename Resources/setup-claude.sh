#!/bin/bash
# Read setup status on request, then install only from the signed app's payload.
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
BASE="$HOME/Library/Application Support/Codex Model Bar"
COMPLETE="$BASE/claude-setup-complete"
PLIST="$HOME/Library/LaunchAgents/com.codex-claude-bridge.plist"
RESOURCES="$(cd "$(dirname "$0")" && pwd)"
MODE="${1:---inspect}"
case "$MODE" in --inspect|--install|--automatic) ;; *) exit 64 ;; esac

existing_setup() {
  [ ! -e "$PLIST" ] && [ ! -L "$PLIST" ] || return 0
  /bin/launchctl print "gui/$(/usr/bin/id -u)/com.codex-claude-bridge" >/dev/null 2>&1
}

update_packaged_model_defaults() {
  # Add only model data to an older Model Bar-owned package. Its existing hot
  # catalogue reload handles this without replacing or restarting the service.
  [ -f "$COMPLETE" ] && [ -f "$PLIST" ] || return 0
  local identity runtime node program archive routes
  identity="$(cat "$COMPLETE")"
  [[ "$identity" =~ ^[a-f0-9]{40}-node[0-9.]+-(arm64|x86_64)$ ]] || return 0
  runtime="$BASE/Claude Bridge/$identity"
  node="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$PLIST" 2>/dev/null)" || return 0
  program="$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:1' "$PLIST" 2>/dev/null)" || return 0
  [ "$node" = "$runtime/node/bin/node" ] && [ "$program" = "$runtime/bridge/src/server.js" ] || return 0
  [ -x "$node" ] && [ -f "$runtime/bridge/src/antigravityAdapter.js" ] || return 0
  archive="$RESOURCES/claude-bridge-$(/usr/bin/uname -m).zip"
  [ -f "$archive" ] || return 0
  routes="$(/usr/bin/unzip -p "$archive" bridge/src/models.json)" || return 0
  "$node" -e '
    const fs=require("fs"), crypto=require("crypto");
    const file=process.argv[1], defaults=JSON.parse(process.argv[2]);
    if (!fs.existsSync(file) || fs.lstatSync(file).isSymbolicLink()) process.exit(0);
    const before=fs.readFileSync(file,"utf8");
    let user; try { user=JSON.parse(before); } catch { process.exit(0); }
    if (!user || typeof user!=="object" || Array.isArray(user)) process.exit(0);
    // The signed package supplies the defaults. Only refresh a generated models
    // list while it still matches our receipt. A manual edit takes ownership.
    const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
    const digest=models=>crypto.createHash("sha256").update(JSON.stringify(models)).digest("hex");
    const managed=Object.hasOwn(user,"models");
    if (managed && (!Array.isArray(user.models) || digest(user.models)!==user.modelBarModelsSHA256)) process.exit(0);
    const installed=JSON.parse(fs.readFileSync(process.argv[3],"utf8"));
    const current=managed ? user.models : installed.filter(m=>m.claudeModel);
    const claude=defaults.filter(m=>m.claudeModel);
    const gemini=defaults.filter(m=>m.antigravityModel);
    const provider=user.antigravityModels;
    const custom=provider!==undefined && !same(provider,user.modelBarDefaultAntigravityModels);
    const next={...user};
    if (claude.length && !same(current,claude)) {
      // Never downgrade a newer catalogue or discard an existing chat route.
      if (current.some(old=>!claude.some(m=>m.slug===old.slug && m.claudeModel===old.claudeModel && (!old.hidden || m.hidden)))) process.exit(0);
      if (custom && (!Array.isArray(provider) || provider.some(p=>claude.some(m=>m.slug===p.slug)))) process.exit(0);
      next.models=claude;
      next.modelBarModelsSHA256=digest(claude);
    }
    // Older bridges append antigravityModels to an explicit models array.
    // Supply Gemini exactly once, retaining any provider override (including []).
    const existing=provider ?? (next.models ? [] : installed.filter(m=>m.antigravityModel));
    if (!custom && gemini.length && !same(existing,gemini)) {
      next.antigravityModels=gemini;
      next.modelBarDefaultAntigravityModels=gemini;
    }
    if (same(user,next)) process.exit(0);
    const temporary=file+".model-bar-"+crypto.randomUUID();
    try {
      fs.writeFileSync(temporary,JSON.stringify(next,null,2)+"\n",
        {flag:"wx",mode:fs.statSync(file).mode&0o777});
      if (fs.readFileSync(file,"utf8")!==before) throw new Error("Bridge settings changed during setup");
      fs.renameSync(temporary,file);
      console.error("Updated the packaged model list without restarting the bridge.");
      process.exitCode=16;
    } finally { if (fs.existsSync(temporary)) fs.unlinkSync(temporary); }
  ' "$HOME/.codex-claude-bridge/config.json" "$routes" "$runtime/bridge/src/models.json"
}

if [ "$MODE" != --inspect ] && existing_setup; then
  update_packaged_model_defaults
  exit 10
fi
# Removing a completed setup is an explicit opt-out. Manual setup can re-add it.
if [ "$MODE" = --automatic ] && [ -f "$COMPLETE" ]; then exit 10; fi
CLAUDE="$(command -v claude || printf '%s' "$HOME/.local/bin/claude")"
if [ "$MODE" = --inspect ]; then
  [ -x "$CLAUDE" ] || exit 11
  # Native Claude Code owns the login. Inspect only status and method, without
  # copying or logging account details. Installing the bridge needs neither.
  AUTH="$("$CLAUDE" auth status --json 2>/dev/null)" || exit 12
  [ "$(printf '%s' "$AUTH" | /usr/bin/plutil -extract loggedIn raw -o - -)" = true ] || exit 12
  [ "$(printf '%s' "$AUTH" | /usr/bin/plutil -extract authMethod raw -o - -)" = claude.ai ] || exit 12
  unset AUTH
  if existing_setup; then exit 10; fi
fi

ARCH="$(/usr/bin/uname -m)"
ARCHIVE="$RESOURCES/claude-bridge-$ARCH.zip"
[ -f "$ARCHIVE" ] || exit 13
[ "$MODE" != --inspect ] || exit 14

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
