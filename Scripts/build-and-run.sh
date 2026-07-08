#!/bin/sh
# Builds LiveTranslater, packages it into a minimal .app bundle, re-signs it
# with the stable local "LiveTranslater Local Dev" code-signing identity (see
# README/session notes), and launches it.
#
# Re-signing with a stable identity on every build matters: swift build's
# default ad-hoc signature is a hash of the binary's own bytes, so it changes
# on every rebuild. macOS's TCC (Screen Recording permission) grant is keyed
# to that code identity, not the bundle ID, so without a stable identity every
# rebuild looks like a new, unapproved app and re-prompts for permission.
set -e

cd "$(dirname "$0")/.."

SIGN_IDENTITY="LiveTranslater Local Dev"
APP_BUNDLE=".build/debug/LiveTranslater.app"

swift build

mkdir -p "$APP_BUNDLE/Contents/MacOS"
if [ ! -f "$APP_BUNDLE/Contents/Info.plist" ]; then
  cat > "$APP_BUNDLE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>LiveTranslater</string>
    <key>CFBundleIdentifier</key>
    <string>com.peterkiel.livetranslater</string>
    <key>CFBundleName</key>
    <string>LiveTranslater</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF
fi

cp .build/debug/LiveTranslater "$APP_BUNDLE/Contents/MacOS/LiveTranslater"
codesign --force --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

pkill -f "LiveTranslater.app/Contents/MacOS/LiveTranslater" 2>/dev/null || true
sleep 1
open "$APP_BUNDLE"
