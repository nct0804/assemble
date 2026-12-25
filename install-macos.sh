#!/bin/sh
set -eu
cd "$(dirname "$0")"

source_app=".build/Contextcrew.app"
applications="/Applications"
installed_app="$applications/Contextcrew.app"
# The app's name before Contextcrew.
former_app="$applications/Assemble.app"

ours() {
    [ ! -L "$1" ] &&
        [ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true)" = "local.switchin.prototype" ]
}

if [ ! -d "$source_app" ]; then
    echo "Build Contextcrew first with sh build-macos.sh." >&2
    exit 1
fi

if [ -L "$installed_app" ] || { [ -e "$installed_app" ] && ! ours "$installed_app"; }; then
    echo "An unrelated item already exists at $installed_app." >&2
    exit 1
fi
if ! ours "$former_app"; then
    former_app=""
elif /usr/bin/pgrep -f "^$former_app/Contents/MacOS/Assemble" >/dev/null; then
    echo "Assemble, the previous version of Contextcrew, is running. Quit it from Settings, then run this again." >&2
    exit 1
fi

stage=$(mktemp -d "$applications/.contextcrew-install.XXXXXX")
# Until the new app has left the stage, the previous ones go back where they were.
finish() {
    kept=""
    if [ -d "$stage/Contextcrew.app" ]; then
        for previous in "$stage"/Previous/*.app; do
            if [ -d "$previous" ] && ! mv "$previous" "$applications/"; then
                kept=1
                echo "The previous app is at $previous." >&2
            fi
        done
    fi
    [ -n "$kept" ] || rm -rf "$stage"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
mkdir "$stage/Previous"
/usr/bin/ditto "$source_app" "$stage/Contextcrew.app"
/usr/bin/codesign --verify --strict "$stage/Contextcrew.app"

for previous in "$installed_app" "$former_app"; do
    if [ -d "$previous" ]; then
        mv "$previous" "$stage/Previous/"
    fi
done
mv "$stage/Contextcrew.app" "$applications/"

echo "Installed $installed_app"
