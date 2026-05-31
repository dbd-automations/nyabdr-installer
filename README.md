# nyabdr-installer

One-command installer for the [`nyabdr-internal`](https://github.com/dbd-automations/nyabdr-internal) Claude Code plugin.

## Install

In Terminal (recommended — you can inspect the script before running it):

```bash
curl -fsSL https://raw.githubusercontent.com/dbd-automations/nyabdr-installer/main/install.sh -o /tmp/nyabdr-install.sh
bash /tmp/nyabdr-install.sh
```

Or as a single pipe (works fine — the script re-opens `/dev/tty` so PAT prompts still function):

```bash
curl -fsSL https://raw.githubusercontent.com/dbd-automations/nyabdr-installer/main/install.sh | bash
```

That's it. The script will:

1. Detect `gh auth` (or prompt for a fine-grained GitHub PAT if `gh` isn't logged in).
2. Verify the token has read access to `dbd-automations/nyabdr-internal`.
3. Persist `GITHUB_TOKEN` to your shell rc file (idempotent — won't duplicate).
4. Idempotently merge the marketplace, enabled-plugin, and a `SessionStart` git-pull hook into `~/.claude/settings.json` (a timestamped backup is written first).
5. Clone the dependency repos (`nyabdrops`, `nyabdr-collateral`) into `~/Downloads/NYABDR/`. Set `NYABDR_ROOT=…` before running to override.
6. Pre-clone the marketplace itself so Claude Code doesn't have to on first launch.

After it finishes:

1. Quit Claude Code completely (Cmd-Q) and relaunch.
2. Say `finish nyabdr setup` — the plugin's `nyabdr-setup` skill will walk you through MCP connections and run smoke tests to confirm everything works.

## Prerequisites

- macOS or Linux
- `git` (Xcode CLI tools on macOS: `xcode-select --install`)
- `python3` (preinstalled on macOS / standard on Linux)
- A GitHub account with access to the `dbd-automations` org
- _Optional_: `gh` CLI logged in — skips the PAT prompt entirely

## What gets installed

```
~/.claude/settings.json              ← merged (backup written)
~/.zshrc (or ~/.bashrc)              ← GITHUB_TOKEN export appended if missing
~/Downloads/NYABDR/nyabdrops         ← cloned
~/Downloads/NYABDR/nyabdr-collateral ← cloned
~/.claude/plugins/marketplaces/nyabdr-internal ← cloned (pre-warm)
```

## Re-running

Safe. Every step is idempotent:

- Token already in shell rc → skipped
- Settings keys already present → no-op
- Repos already cloned → `git pull --ff-only` instead of re-clone
- Marketplace already cloned → pulled

## Uninstalling

```bash
rm -rf ~/.claude/plugins/marketplaces/nyabdr-internal
rm -rf ~/.claude/plugins/cache/nyabdr-internal
# then hand-edit ~/.claude/settings.json to remove the three keys
# and remove the GITHUB_TOKEN line from ~/.zshrc
```

## License

Internal use only — Not Your Average BDR.
