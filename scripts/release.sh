#!/bin/bash
# Publishes a GitHub release that installed apps will offer as an update.
# Usage: scripts/release.sh "Notas de la versión"   (or: make release NOTES="...")
# The tag comes from the same commit count bundle.sh uses for the app version,
# so the updater's comparison always matches what is inside the zip.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -z "$(git status --porcelain)" ] || { echo "Hay cambios sin commit; haz commit primero."; exit 1; }
version="0.$(git rev-list --count HEAD)"
notes="${1:-Versión $version}"

scripts/dist.sh
git push origin HEAD
gh release create "v$version" build/AI-Flow-Sessions.zip --target "$(git rev-parse HEAD)" \
  --title "AI Flow Sessions $version" --notes "$notes"
echo "Publicada v$version: las apps instaladas la ofrecerán como actualización."
