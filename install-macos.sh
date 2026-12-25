#!/bin/sh
set -eu
cd "$(dirname "$0")"

source_app=".build/Contextcrew.app"
applications="/Applications"
installed_app="$applications/Contextcrew.app"

ours() {
    [ ! -L "$1" ] &&
        [ "$(/usr/bin/plutil -extract CFBundleName raw "$1/Contents/Info.plist" 2>/dev/null || true)" = "Contextcrew" ] &&
        [ -f "$1/Contents/Resources/MenuMark.pdf" ]
}

if [ ! -d "$source_app" ]; then
    echo "Build Contextcrew first with sh build-macos.sh." >&2
    exit 1
fi

if [ -L "$installed_app" ] || { [ -e "$installed_app" ] && ! ours "$installed_app"; }; then
    echo "An unrelated item already exists at $installed_app." >&2
    exit 1
fi

stage=$(mktemp -d "$applications/.contextcrew-install.XXXXXX")
# Until the new app has left the stage, the previous one goes back where it was.
finish() {
    previous="$stage/Previous/Contextcrew.app"
    if [ -d "$stage/Contextcrew.app" ] && [ -d "$previous" ] && ! mv "$previous" "$applications/"; then
        echo "The previous app is at $previous." >&2
    else
        rm -rf "$stage"
    fi
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
mkdir "$stage/Previous"
/usr/bin/ditto "$source_app" "$stage/Contextcrew.app"
/usr/bin/codesign --verify --strict "$stage/Contextcrew.app"

if [ -d "$installed_app" ]; then
    mv "$installed_app" "$stage/Previous/"
fi
mv "$stage/Contextcrew.app" "$applications/"

echo "Installed $installed_app"
