#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=".build/Contextcrew.app"
# Keep the designated requirement stable across local rebuilds when possible.
identity=${CONTEXTCREW_SIGN_IDENTITY:-${ASSEMBLE_SIGN_IDENTITY:-${SWITCHIN_SIGN_IDENTITY:-}}}
if [ -z "$identity" ]; then
    candidates=$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}')
    identity=$(printf '%s\n' "$candidates" | awk 'NF {id=$1; n++} END {if(n==1) print id}')
    if [ -z "$identity" ]; then
        # Builds from before the app was renamed count too.
        for existing in "$app" .build/Assemble.app .build/Switchin.app; do
            if codesign -dv "$existing" 2>&1 | grep -q '^Authority='; then
                echo "Set CONTEXTCREW_SIGN_IDENTITY to preserve the existing signing identity." >&2
                exit 1
            fi
        done
        echo "Using ad hoc signing. macOS may require Accessibility approval again." >&2
        identity=-
    fi
fi
mkdir -p .build
scratch=$(mktemp -d .build/contextcrew-build.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
staged="$scratch/Contextcrew.app"
contents="$staged/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp docs/brand/Contextcrew.icns docs/brand/MenuMark.pdf "$contents/Resources/"
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos14.0" -module-cache-path .build/modules \
        Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift Sessions.swift \
        SessionsView.swift SessionActivity.swift Tasks.swift CompressedSessions.swift CodexImport.swift ClaudeImport.swift \
        ClaudeCodeUsage.swift -o "$scratch/$arch"
done
lipo -create "$scratch/arm64" "$scratch/x86_64" -output "$contents/MacOS/Contextcrew"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Contextcrew</string>
    <key>CFBundleIdentifier</key><string>local.switchin.prototype</string>
    <key>CFBundleIconFile</key><string>Contextcrew.icns</string>
    <key>CFBundleName</key><string>Contextcrew</string>
    <key>CFBundleDisplayName</key><string>Contextcrew</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.2</string>
    <key>CFBundleVersion</key><string>5</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign "$identity" "$staged"
if [ -d "$app" ]; then
    mv "$app" "$scratch/previous.app"
fi
if ! mv "$staged" "$app"; then
    if [ -d "$scratch/previous.app" ]; then
        mv "$scratch/previous.app" "$app" || trap - EXIT
    fi
    exit 1
fi
