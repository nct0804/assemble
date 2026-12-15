#!/bin/sh
set -eu
cd "$(dirname "$0")"
contents=".build/Switchin.app/Contents"
mkdir -p "$contents/MacOS"
swiftc -module-cache-path .build/modules Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift -o "$contents/MacOS/Switchin"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Switchin</string>
    <key>CFBundleIdentifier</key><string>local.switchin.prototype</string>
    <key>CFBundleName</key><string>Switchin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - .build/Switchin.app
