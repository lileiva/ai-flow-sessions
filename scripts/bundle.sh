#!/bin/bash
# Builds build/AI Flow Sessions.app (release, ad-hoc signed). `make install` copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/AI Flow Sessions.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

# UNIVERSAL=1 builds Apple Silicon + Intel. Command Line Tools lack xcbuild, so
# `--arch a --arch b` fails: build each triple and merge them with lipo.
if [ "${UNIVERSAL:-0}" = 1 ]; then
  for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.0" --product ClaudeSessions
  done
  bin=$(swift build -c release --triple arm64-apple-macosx14.0 --show-bin-path)
  binx=$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)
  lipo -create "$bin/ClaudeSessions" "$binx/ClaudeSessions" -output "$app/Contents/MacOS/ClaudeSessions"
else
  swift build -c release --product ClaudeSessions
  bin=$(swift build -c release --show-bin-path)
  cp "$bin/ClaudeSessions" "$app/Contents/MacOS/ClaudeSessions"
fi
# SwiftPM resource bundles (SwiftTerm) are looked up in Contents/Resources.
for b in "$bin"/*.bundle; do [ -e "$b" ] && cp -R "$b" "$app/Contents/Resources/"; done

if [ ! -f build/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

version=$(git rev-list --count HEAD 2>/dev/null || echo 1)
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AI Flow Sessions</string>
  <key>CFBundleDisplayName</key><string>AI Flow Sessions</string>
  <key>CFBundleIdentifier</key><string>io.github.lileiva.ai-flow-sessions</string>
  <key>CFBundleExecutable</key><string>ClaudeSessions</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Para llevarte a la pestaña de iTerm2 o Terminal donde corre cada sesión de Claude.</string>
</dict>
</plist>
PLIST

# Stable identity (scripts/setup-signing.sh) keeps macOS permissions across rebuilds;
# fall back to ad-hoc, which makes macOS ask for permissions again after each install.
KC="$HOME/.claude-sessions/signing.keychain-db"
ID="Claude Sessions Local Signing"
if [ "${ADHOC:-0}" != 1 ] && [ -f "$KC" ] && security find-identity -v -p codesigning "$KC" 2>/dev/null | grep -q "$ID"; then
  security unlock-keychain -p claude-sessions "$KC"
  codesign --force --deep --sign "$ID" "$app"
else
  echo "Aviso: firmando ad-hoc (corre scripts/setup-signing.sh una vez para no perder permisos)"
  codesign --force --deep --sign - "$app"
fi
echo "Built $app"
