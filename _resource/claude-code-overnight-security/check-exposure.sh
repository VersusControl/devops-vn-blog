#!/usr/bin/env bash
# Read-only check of the settings and files that decide how exposed an unattended
# Claude Code session is. It prints names and counts only, never a secret value.
#
# Usage: ./check-exposure.sh [path-to-a-repository]   (default: current directory)
#        SETTINGS_FILE=settings.safer.json ./check-exposure.sh   (check another settings file)
set -uo pipefail

REPO="${1:-.}"
USER_SETTINGS="${SETTINGS_FILE:-$HOME/.claude/settings.json}"
warn=0

ok()   { printf '  [ OK ] %s\n' "$*"; }
bad()  { printf '  [WARN] %s\n' "$*"; warn=$((warn + 1)); }
info() { printf '  [INFO] %s\n' "$*"; }

# Print one value from a JSON file, or "unset". Values here are settings, not secrets.
json_get() {
  python3 -I - "$1" "$2" <<'PY'
import json, sys
path, key = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(path))
except Exception:
    print("unset"); sys.exit()
for part in key.split("."):
    data = data.get(part) if isinstance(data, dict) else None
print("unset" if data is None else json.dumps(data))
PY
}

echo "1. Permission mode (user settings: $USER_SETTINGS)"
mode=$(json_get "$USER_SETTINGS" permissions.defaultMode)
accepted=$(json_get "$USER_SETTINGS" skipDangerousModePermissionPrompt)
disabled=$(json_get "$USER_SETTINGS" permissions.disableBypassPermissionsMode)
case "$mode" in
  '"bypassPermissions"') bad "defaultMode is bypassPermissions: every session skips all permission checks" ;;
  unset) ok "defaultMode not set (Claude Code uses its built-in starting mode)" ;;
  *) ok "defaultMode is $mode" ;;
esac
[ "$accepted" = "true" ] && bad "the bypass-mode warning was accepted once, so later sessions skip it"
if [ "$disabled" = '"disable"' ]; then ok "bypassPermissions mode is disabled"
else info "bypassPermissions mode is not disabled (permissions.disableBypassPermissionsMode)"; fi

echo "2. Sandbox for Bash commands"
if [ "$(json_get "$USER_SETTINGS" sandbox.enabled)" = "true" ]; then ok "sandbox.enabled is true"
else bad "sandbox is off: Bash commands can read and write anything your user can"; fi
if [ "$(json_get "$USER_SETTINGS" sandbox.network.strictAllowlist)" = "true" ]; then
  ok "network strictAllowlist is on"
else info "strictAllowlist is off: in bypass mode, sandboxed commands reach any host"; fi
creds=$(json_get "$USER_SETTINGS" sandbox.credentials.files)
if [ "$creds" = "unset" ]; then bad "no sandbox.credentials file entries: sandboxed commands can read ~/.aws, ~/.ssh"
else ok "sandbox.credentials lists credential files"; fi

echo "3. Secrets in the environment of the commands Claude runs"
scrub=$(json_get "$USER_SETTINGS" env.CLAUDE_CODE_SUBPROCESS_ENV_SCRUB)
if [ "$scrub" = '"1"' ] || [ "${CLAUDE_CODE_SUBPROCESS_ENV_SCRUB:-}" = "1" ]; then
  ok "CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1"
else
  bad "CLAUDE_CODE_SUBPROCESS_ENV_SCRUB is not set: tokens in the environment reach every command"
fi
# Count processes whose environment carries a session messaging token (value never printed).
name="CLAUDE_CODE_""MESSAGING_TOKEN"
# pgrep can't search environments, so read them from ps -E.
# shellcheck disable=SC2009
count=$(ps -axwwE -o args= 2>/dev/null | grep -c "$name=" || true)
[ "${count:-0}" -gt 0 ] && info "$count running processes carry $name in their environment"

echo "4. Messages from other sessions"
inbound=$(json_get "$USER_SETTINGS" crossSessionInbound)
if [ "$inbound" = "unset" ]; then info "crossSessionInbound not set (default rules depend on permission modes)"
else ok "crossSessionInbound is $inbound"; fi

echo "5. What the repository can run ($REPO)"
for f in "$REPO/.claude/settings.json" "$REPO/.claude/settings.local.json"; do
  [ -f "$f" ] || continue
  events=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("hooks",{}).keys()))' "$f" 2>/dev/null)
  [ -n "$events" ] && bad "$f declares hooks: $events (read each command before you run claude here)"
  envkeys=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("env",{}).keys()))' "$f" 2>/dev/null)
  [ -n "$envkeys" ] && info "$f sets env: $envkeys"
done
if [ -f "$REPO/.mcp.json" ]; then
  servers=$(python3 -I -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1])).get("mcpServers",{}).keys()))' "$REPO/.mcp.json" 2>/dev/null)
  bad ".mcp.json declares MCP servers: ${servers:-?} (claude -p connects them without asking)"
fi
for p in CLAUDE.md .claude/CLAUDE.md .claude/agents .claude/skills .claude/commands; do
  [ -e "$REPO/$p" ] && info "$p exists: Claude reads it as instructions, so read it too"
done

echo "6. Plaintext credentials an attacker would look for (names only)"
found=0
if [ -f "$HOME/.aws/credentials" ]; then bad "plaintext AWS keys file: ~/.aws/credentials"; found=1; fi
keys=$(find "$HOME/.ssh" -maxdepth 1 -type f -name 'id_*' ! -name '*.pub' 2>/dev/null | wc -l | tr -d ' ')
if [ "$keys" -gt 0 ]; then info "$keys SSH private key file(s) in ~/.ssh"; found=1; fi
if grep -qs '_authToken' "$HOME/.npmrc"; then bad "npm auth token in ~/.npmrc"; found=1; fi
if [ -f "$HOME/.netrc" ]; then bad "plaintext logins file: ~/.netrc"; found=1; fi
envfiles=$(find "$REPO" -maxdepth 3 -name '.env*' -type f ! -name '*.example' 2>/dev/null | wc -l | tr -d ' ')
if [ "$envfiles" -gt 0 ]; then info "$envfiles .env file(s) in the repository"; found=1; fi
[ "$found" -eq 0 ] && ok "none of the usual plaintext credential files found"

echo
echo "Warnings: $warn"
