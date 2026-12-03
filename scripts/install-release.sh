#!/bin/bash
# Installer shipped inside the release zip. Run it from the unzipped folder:
#   bash install.sh
# Copies the app to ~/Applications, clears the download quarantine (the app is not
# notarized), and registers the Claude Code hook that feeds the app.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="AI Flow Sessions.app"

if ! [ -x /usr/bin/jq ] && ! command -v jq >/dev/null; then
  echo "Falta jq. Instálalo con: brew install jq   (macOS 15+ ya lo trae)"; exit 1
fi
command -v claude >/dev/null || [ -x "$HOME/.local/bin/claude" ] \
  || echo "Aviso: no encontré 'claude'. Instala Claude Code para que la app tenga sesiones que mostrar."

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/$APP_NAME"
cp -R "$here/$APP_NAME" "$HOME/Applications/"
xattr -dr com.apple.quarantine "$HOME/Applications/$APP_NAME" 2>/dev/null || true
echo "App instalada en ~/Applications/$APP_NAME"

# The hook must live at a stable path: settings.json points to it.
dir="$HOME/.claude-sessions"
mkdir -p "$dir"
cp "$here/claude-sessions-hook.sh" "$dir/claude-sessions-hook.sh"
chmod +x "$dir/claude-sessions-hook.sh"
bash "$here/install-hooks.sh" "$dir/claude-sessions-hook.sh"

echo "Listo. Las sesiones de Claude Code que abras desde ahora aparecerán en la app."
open "$HOME/Applications/$APP_NAME"
