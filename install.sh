#!/bin/sh
# Downloads the latest release of Contextcrew, checks it, installs it and opens it.
set -eu

fail() {
    echo "$1" >&2
    exit 1
}

ours() {
    [ ! -L "$1" ] &&
        [ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true)" = "local.switchin.prototype" ]
}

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

# In a function, so an interrupted download of this script runs nothing.
main() {
    release="https://github.com/nct0804/contextcrew/releases/latest/download"
    applications="/Applications"

    [ "$(uname)" = Darwin ] || fail "Contextcrew needs a Mac."
    [ "$(/usr/bin/sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Contextcrew needs macOS 14 or later."
    [ -w "$applications" ] || applications="$HOME/Applications"
    app="$applications/Contextcrew.app"
    # The app's name before Contextcrew.
    former="$applications/Assemble.app"

    if [ -L "$app" ] || { [ -e "$app" ] && ! ours "$app"; }; then
        fail "An unrelated item already exists at $app."
    fi
    if /usr/bin/pgrep -f "^$app/Contents/MacOS/Contextcrew" >/dev/null; then
        fail "Contextcrew is running. Quit it from Settings, then run this again."
    fi
    if ! ours "$former"; then
        former=""
    elif /usr/bin/pgrep -f "^$former/Contents/MacOS/Assemble" >/dev/null; then
        fail "Assemble, the previous version of Contextcrew, is running. Quit it from Settings, then run this again."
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

    for previous in "$app" "$former"; do
        if [ -d "$previous" ]; then
            mv "$previous" "$stage/Previous/" || fail "Contextcrew could not be installed."
        fi
    done
    mv "$stage/Contextcrew.app" "$applications/" || fail "Contextcrew could not be installed."

    echo "Installed $app"
    /usr/bin/open "$app"
    echo "Look for the Contextcrew icon in the menu bar."
}

main
