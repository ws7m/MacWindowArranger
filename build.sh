#!/bin/zsh
# Build WindowArranger.app once and install it in ~/Applications.
# Layouts, app paths and window positions live in ~/Documents/WindowArranger.json, so changing
# them never needs a rebuild. (Rebuilding makes macOS ask for Accessibility permission again.)
set -euo pipefail
cd "${0:A:h}"

APP="${DEST:-$HOME/Applications}/WindowArranger.app"
rm -rf build "$APP"
mkdir -p build/WindowArranger.app/Contents/MacOS

swiftc -O -swift-version 5 Sources/main.swift -o build/WindowArranger.app/Contents/MacOS/WindowArranger

cat > build/WindowArranger.app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>WindowArranger</string>
  <key>CFBundleIdentifier</key><string>local.windowarranger</string>
  <key>CFBundleName</key><string>WindowArranger</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

# Sign with the self-signed "WindowArranger Code Signing" certificate in the login keychain, so
# macOS ties the Accessibility permission to the certificate instead of to this exact build and
# the permission survives rebuilds. Falls back to ad-hoc signing (permission lost on every rebuild).
IDENTITY="WindowArranger Code Signing"
if security find-identity -p codesigning | grep -q "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" build/WindowArranger.app
else
  echo "Certificate \"$IDENTITY\" not found; signing ad-hoc." >&2
  codesign --force --sign - build/WindowArranger.app
fi
mkdir -p "${APP:h}"
mv build/WindowArranger.app "$APP"
rmdir build

# Register the installed copy with LaunchServices so `open -a WindowArranger` and Alfred find it,
# and forget the temporary build copy.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$PWD/build/WindowArranger.app" 2>/dev/null || true
"$LSREGISTER" -f "$APP"
echo "Installed $APP"
