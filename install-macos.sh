#!/bin/sh
set -eu
cd "$(dirname "$0")"

source_app=".build/Assemble.app"
installed_app="/Applications/Assemble.app"

if [ ! -d "$source_app" ]; then
    echo "Build Assemble first with sh build-macos.sh." >&2
    exit 1
fi

if [ -L "$installed_app" ] || { [ -e "$installed_app" ] &&
    [ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$installed_app/Contents/Info.plist" 2>/dev/null || true)" != "local.switchin.prototype" ]; }; then
    echo "An unrelated item already exists at $installed_app." >&2
    exit 1
fi

stage=$(mktemp -d /Applications/.assemble-install.XXXXXX)
trap 'rm -rf "$stage"' EXIT
/usr/bin/ditto "$source_app" "$stage/Assemble.app"
/usr/bin/codesign --verify --strict "$stage/Assemble.app"

if [ -d "$installed_app" ]; then
    mv "$installed_app" "$stage/Previous.app"
fi
if ! mv "$stage/Assemble.app" "$installed_app"; then
    if [ -d "$stage/Previous.app" ] && ! mv "$stage/Previous.app" "$installed_app"; then
        trap - EXIT
        echo "The previous app is at $stage/Previous.app." >&2
    fi
    exit 1
fi

echo "Installed $installed_app"
