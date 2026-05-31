#!/usr/bin/env bash
# NYABDR Claude Code plugin installer.
# Run with: curl -fsSL https://raw.githubusercontent.com/dbd-automations/nyabdr-installer/main/install.sh | bash
#
# Idempotent: safe to re-run. Won't duplicate settings, won't re-clone repos,
# won't re-add the GITHUB_TOKEN export.

set -euo pipefail

# If we were invoked via `curl … | bash`, stdin is the script pipe — not the terminal.
# Re-open stdin from /dev/tty so interactive prompts (PAT entry) work. If there's no tty
# (e.g. a CI environment), leave it alone; the script will fall back to env vars.
if [[ ! -t 0 ]] && [[ -e /dev/tty ]]; then
  exec </dev/tty
fi

# ---------- colours ----------
if [[ -t 1 ]]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; BLUE=$'\033[34m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; RED=''; GREEN=''; YELLOW=''; BLUE=''; RESET=''
fi

say()   { printf "%s\n" "${BLUE}${BOLD}==>${RESET} $*"; }
ok()    { printf "%s\n" "${GREEN}✓${RESET} $*"; }
warn()  { printf "%s\n" "${YELLOW}!${RESET} $*"; }
fail()  { printf "%s\n" "${RED}✗${RESET} $*" >&2; exit 1; }
ask()   { printf "%s" "${BOLD}? ${RESET}$* "; }

# ---------- banner ----------
cat <<'BANNER'
┌──────────────────────────────────────────────┐
│   NYABDR Claude Code plugin installer        │
│   Author: Not Your Average BDR               │
└──────────────────────────────────────────────┘
BANNER

# ---------- sanity checks ----------
say "Checking prerequisites"

command -v git >/dev/null || fail "git not found. Install Xcode CLI tools: xcode-select --install"
ok "git OK"

if ! command -v python3 >/dev/null; then
  fail "python3 not found. Run: xcode-select --install"
fi
ok "python3 OK"

case "$(uname -s)" in
  Darwin) PLATFORM=mac ;;
  Linux)  PLATFORM=linux ;;
  *) fail "Unsupported platform: $(uname -s). This installer only supports macOS and Linux." ;;
esac
ok "Platform: $PLATFORM"

# ---------- repo paths ----------
NYABDR_ROOT="${NYABDR_ROOT:-$HOME/Downloads/NYABDR}"
MARKETPLACE_DIR="$HOME/.claude/plugins/marketplaces/nyabdr-internal"
SETTINGS_FILE="$HOME/.claude/settings.json"

say "Repos will be cloned to: ${BOLD}${NYABDR_ROOT}${RESET}"
say "Claude settings file:    ${BOLD}${SETTINGS_FILE}${RESET}"

# ---------- step 1: GitHub auth ----------
say "Step 1/4: GitHub auth"

GITHUB_TOKEN_RESOLVED=""

if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  if GITHUB_TOKEN_RESOLVED="$(gh auth token 2>/dev/null)" && [[ -n "$GITHUB_TOKEN_RESOLVED" ]]; then
    ok "Using token from gh CLI (already authenticated as $(gh api user -q .login 2>/dev/null || echo '?'))"
  fi
fi

if [[ -z "$GITHUB_TOKEN_RESOLVED" ]]; then
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    GITHUB_TOKEN_RESOLVED="$GITHUB_TOKEN"
    ok "Using \$GITHUB_TOKEN from current shell"
  else
    warn "No \`gh\` CLI auth found and \$GITHUB_TOKEN is not set."
    cat <<HOWTO

You need a fine-grained GitHub PAT with read access to:
  - dbd-automations/nyabdr-internal       (plugin source)
  - dbd-automations/nyabdrops             (CRM repo — only if you'll use edit-crm)
  - dbd-automations/nyabdr-collateral     (landing pages — only if you'll use follow-up-page)

Create one at: ${BLUE}https://github.com/settings/tokens?type=beta${RESET}
Scope:  Repository access → 'Only select repositories' → pick the three above
Perms:  Contents = Read (Read+Write if you'll be editing skills or shipping pages)

HOWTO
    ask "Paste your PAT (ghp_… / github_pat_…), or Ctrl-C to abort:"
    read -rs GITHUB_TOKEN_RESOLVED
    echo
    [[ -n "$GITHUB_TOKEN_RESOLVED" ]] || fail "No token provided. Aborting."
  fi
fi

# Verify the token works
say "Verifying token has access to dbd-automations/nyabdr-internal"
HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $GITHUB_TOKEN_RESOLVED" \
  -H "Accept: application/vnd.github+json" \
  https://api.github.com/repos/dbd-automations/nyabdr-internal)
case "$HTTP_STATUS" in
  200) ok "Token works" ;;
  401) fail "Token rejected (401). Check that it's valid and not expired." ;;
  403) fail "Token forbidden (403). Likely missing read access to dbd-automations/nyabdr-internal." ;;
  404) fail "Repo not visible (404). Token needs access to dbd-automations/nyabdr-internal." ;;
  *)   fail "Unexpected HTTP $HTTP_STATUS from GitHub. Aborting." ;;
esac

# Persist to ~/.zshrc if not already present
SHELL_RC="$HOME/.zshrc"
if [[ ! -f "$SHELL_RC" ]]; then
  SHELL_RC="$HOME/.bashrc"
fi

if [[ -f "$SHELL_RC" ]] && grep -q "^export GITHUB_TOKEN=" "$SHELL_RC"; then
  warn "GITHUB_TOKEN already set in $SHELL_RC — not overwriting"
else
  printf '\n# Added by nyabdr-installer\nexport GITHUB_TOKEN=%q\n' "$GITHUB_TOKEN_RESOLVED" >> "$SHELL_RC"
  ok "Added GITHUB_TOKEN export to $SHELL_RC"
fi
export GITHUB_TOKEN="$GITHUB_TOKEN_RESOLVED"

# ---------- step 2: settings.json merge ----------
say "Step 2/4: Configuring Claude Code (~/.claude/settings.json)"

mkdir -p "$HOME/.claude"
[[ -f "$SETTINGS_FILE" ]] || echo '{}' > "$SETTINGS_FILE"

# Back up before editing
BACKUP="${SETTINGS_FILE}.bak.$(date +%s)"
cp "$SETTINGS_FILE" "$BACKUP"
ok "Backup saved: $BACKUP"

python3 - "$SETTINGS_FILE" <<'PY'
import json, sys

path = sys.argv[1]
with open(path) as f:
    txt = f.read().strip()
data = json.loads(txt) if txt else {}

# extraKnownMarketplaces
data.setdefault("extraKnownMarketplaces", {})
data["extraKnownMarketplaces"]["nyabdr-internal"] = {
    "source": {"source": "github", "repo": "dbd-automations/nyabdr-internal"},
    "autoUpdate": True,
}

# enabledPlugins
data.setdefault("enabledPlugins", {})
data["enabledPlugins"]["nyabdr-internal@nyabdr-internal"] = True

# SessionStart hook — append if not present (don't dedupe other hooks)
hooks = data.setdefault("hooks", {})
sess = hooks.setdefault("SessionStart", [])
PULL_CMD = (
    "git -C ~/.claude/plugins/marketplaces/nyabdr-internal fetch origin --quiet 2>/dev/null && "
    "git -C ~/.claude/plugins/marketplaces/nyabdr-internal pull --ff-only --quiet 2>/dev/null; true"
)
already = False
for entry in sess:
    for h in entry.get("hooks", []) or []:
        if h.get("type") == "command" and "marketplaces/nyabdr-internal" in (h.get("command") or ""):
            already = True
            break
if not already:
    sess.append({
        "matcher": "*",
        "hooks": [{"type": "command", "command": PULL_CMD}],
    })

with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")

print("settings.json updated")
PY

ok "Marketplace + plugin + SessionStart pull hook configured"

# ---------- step 3: clone dependency repos ----------
say "Step 3/4: Cloning dependency repos to $NYABDR_ROOT"
mkdir -p "$NYABDR_ROOT"

clone_or_pull() {
  local repo="$1"
  local target="$NYABDR_ROOT/$(basename "$repo")"
  if [[ -d "$target/.git" ]]; then
    if (cd "$target" && git pull --ff-only --quiet) 2>/dev/null; then
      ok "$repo already cloned — pulled latest"
    else
      warn "$repo already cloned at $target but pull failed (local changes?). Skipping."
    fi
  else
    if git clone --quiet "https://${GITHUB_TOKEN}@github.com/${repo}.git" "$target"; then
      ok "Cloned $repo → $target"
    else
      warn "Could not clone $repo — your token may not have access to it. Skipping (this is fine if you won't use the matching skill)."
    fi
  fi
}

clone_or_pull "dbd-automations/nyabdrops"
clone_or_pull "dbd-automations/nyabdr-collateral"

# ---------- step 4: prime the plugin marketplace clone ----------
say "Step 4/4: Priming the plugin marketplace"
mkdir -p "$(dirname "$MARKETPLACE_DIR")"
if [[ -d "$MARKETPLACE_DIR/.git" ]]; then
  (cd "$MARKETPLACE_DIR" && git pull --ff-only --quiet) && ok "Marketplace already present — pulled latest"
else
  git clone --quiet "https://${GITHUB_TOKEN}@github.com/dbd-automations/nyabdr-internal.git" "$MARKETPLACE_DIR" \
    && ok "Marketplace cloned to $MARKETPLACE_DIR" \
    || warn "Could not pre-clone the marketplace. Claude Code will fetch it on next launch."
fi

# ---------- done ----------
cat <<'DONE'

╭──────────────────────────────────────────────────────╮
│   ✓ Setup complete                                   │
╰──────────────────────────────────────────────────────╯

Next steps:

  1. Quit Claude Code completely (Cmd-Q), then relaunch.
     The plugin will auto-load and all skills will appear.

  2. Inside Claude Code, say:

         finish nyabdr setup

     The nyabdr-setup skill will walk you through MCP
     connections, validate Slack channels + Fellow + CRM,
     and run a smoke test for each skill so you know
     exactly what works.

  3. (Optional) `source ~/.zshrc` in any open terminal
     to pick up the new GITHUB_TOKEN export.

DONE
