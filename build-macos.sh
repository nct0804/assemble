#!/bin/sh
set -eu
cd "$(dirname "$0")"
# Keep the designated requirement stable across local rebuilds when possible.
identity=${SWITCHIN_SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    candidates=$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}')
    identity=$(printf '%s\n' "$candidates" | awk 'NF {id=$1; n++} END {if(n==1) print id}')
    if [ -z "$identity" ]; then
        if codesign -dv .build/Switchin.app 2>&1 | grep -q '^Authority='; then
            echo "Set SWITCHIN_SIGN_IDENTITY to preserve the existing signing identity." >&2
            exit 1
        fi
        echo "Using ad hoc signing. macOS may require Accessibility approval again." >&2
        identity=-
    fi
fi
contents=".build/Switchin.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp docs/brand/Switchin.icns "$contents/Resources/Switchin.icns"
swiftc -module-cache-path .build/modules Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift Sessions.swift SessionsView.swift SessionActivity.swift Tasks.swift CompressedSessions.swift -o "$contents/MacOS/Switchin"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Switchin</string>
    <key>CFBundleIdentifier</key><string>local.switchin.prototype</string>
    <key>CFBundleIconFile</key><string>Switchin.icns</string>
    <key>CFBundleName</key><string>Switchin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign "$identity" .build/Switchin.app
