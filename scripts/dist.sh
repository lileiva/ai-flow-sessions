#!/bin/bash
# Builds the downloadable release: build/AI-Flow-Sessions.zip with a universal,
# ad-hoc signed app, the hook and install.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=1 ADHOC=1 scripts/bundle.sh

out="build/dist/AI Flow Sessions"
rm -rf build/dist build/AI-Flow-Sessions.zip
mkdir -p "$out"
cp -R "build/AI Flow Sessions.app" "$out/"
cp hooks/claude-sessions-hook.sh scripts/install-hooks.sh "$out/"
cp scripts/install-release.sh "$out/install.sh"
chmod +x "$out"/*.sh

# ditto keeps the code signature and bundle metadata intact (plain zip can break them).
ditto -c -k --keepParent "$out" build/AI-Flow-Sessions.zip
echo "Built build/AI-Flow-Sessions.zip"
