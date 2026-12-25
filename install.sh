#!/bin/sh
# Downloads the latest release of Contextcrew, checks it, installs it and opens it.
set -eu

fail() {
    echo "$1" >&2
    exit 1
}

ours() {
    [ ! -L "$1" ] &&
        [ "$(/usr/bin/plutil -extract CFBundleName raw "$1/Contents/Info.plist" 2>/dev/null || true)" = "Contextcrew" ] &&
        [ -f "$1/Contents/Resources/MenuMark.pdf" ]
}

# Until the new app has left the stage, the previous one goes back where it was.
finish() {
    previous="$stage/Previous/Contextcrew.app"
    if [ -d "$stage/Contextcrew.app" ] && [ -d "$previous" ] && ! mv "$previous" "$applications/"; then
        echo "The previous app is at $previous." >&2
    else
        rm -rf "$stage"
    fi
}

# In a function, so an interrupted download of this script runs nothing.
main() {
    release="https://github.com/nct0804/contextcrew/releases/latest/download"
    applications="/Applications"

    [ "$(uname)" = Darwin ] || fail "Contextcrew needs a Mac."
    [ "$(/usr/bin/sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Contextcrew needs macOS 14 or later."
    [ -w "$applications" ] || applications="$HOME/Applications"
    app="$applications/Contextcrew.app"

    if [ -L "$app" ] || { [ -e "$app" ] && ! ours "$app"; }; then
        fail "An unrelated item already exists at $app."
    fi
    if /usr/bin/pgrep -f "^$app/Contents/MacOS/Contextcrew" >/dev/null; then
        fail "Contextcrew is running. Quit it from Settings, then run this again."
    fi

    mkdir -p "$applications"
    stage=$(mktemp -d "$applications/.contextcrew-install.XXXXXX")
    trap finish EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$stage/Previous"

    echo "Downloading Contextcrew..."
    /usr/bin/curl -fsSL "$release/Contextcrew.zip" -o "$stage/Contextcrew.zip" &&
        /usr/bin/curl -fsSL "$release/Contextcrew.zip.sha256" -o "$stage/Contextcrew.zip.sha256" ||
        fail "The download failed. Nothing was changed."
    (cd "$stage" && /usr/bin/shasum -a 256 -c Contextcrew.zip.sha256 >/dev/null 2>&1) ||
        fail "The download does not match its checksum. Nothing was changed."
    /usr/bin/ditto -x -k "$stage/Contextcrew.zip" "$stage"
    /usr/bin/codesign --verify --strict "$stage/Contextcrew.app" || fail "The app is damaged. Nothing was changed."

    if [ -d "$app" ]; then
        mv "$app" "$stage/Previous/" || fail "Contextcrew could not be installed."
    fi
    mv "$stage/Contextcrew.app" "$applications/" || fail "Contextcrew could not be installed."

    echo "Installed $app"
    /usr/bin/open "$app"
    echo "Look for the Contextcrew icon in the menu bar."
}

main
