#!/bin/bash
# Adds the claude-sessions hook to ~/.claude/settings.json (backup first). Idempotent.
# Usage: install-hooks.sh [hook-path]  (default: this repo's hooks/claude-sessions-hook.sh)
set -euo pipefail
settings="$HOME/.claude/settings.json"
hook="${1:-$(cd "$(dirname "$0")/.." && pwd)/hooks/claude-sessions-hook.sh}"
[ -f "$settings" ] || echo '{}' > "$settings"

backup="$settings.bak-claude-sessions-$(date +%Y%m%d%H%M%S)"
cp "$settings" "$backup"

jq --arg cmd "$hook" '
  .hooks //= {} |
  reduce ("SessionStart","SessionEnd","UserPromptSubmit","PostToolUse","Stop","Notification") as $ev (.;
    .hooks[$ev] //= [] |
    if any(.hooks[$ev][]; any(.hooks[]?; .command == $cmd)) then .
    else .hooks[$ev] += [{"hooks":[{"type":"command","command":$cmd}]}] end)
' "$backup" > "$settings"

echo "Hooks installed in $settings (backup: $backup)"
