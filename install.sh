#!/bin/sh
# Downloads the latest release of Assemble, checks it, installs it and opens it.
set -eu

fail() {
    echo "$1" >&2
    exit 1
}

# In a function, so an interrupted download of this script runs nothing.
main() {
    release="https://github.com/nct0804/assemble/releases/latest/download"
    applications="/Applications"

    [ "$(uname)" = Darwin ] || fail "Assemble needs a Mac."
    [ "$(/usr/bin/sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "Assemble needs macOS 14 or later."
    [ -w "$applications" ] || applications="$HOME/Applications"
    app="$applications/Assemble.app"

    if [ -L "$app" ] || { [ -e "$app" ] &&
        [ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)" != "local.switchin.prototype" ]; }; then
        fail "An unrelated item already exists at $app."
    fi
    if /usr/bin/pgrep -f "^$app/Contents/MacOS/Assemble" >/dev/null; then
        fail "Assemble is running. Quit it from Settings, then run this again."
    fi

    mkdir -p "$applications"
    stage=$(mktemp -d "$applications/.assemble-install.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    trap 'exit 1' HUP INT TERM

    echo "Downloading Assemble..."
    /usr/bin/curl -fsSL "$release/Assemble.zip" -o "$stage/Assemble.zip" &&
        /usr/bin/curl -fsSL "$release/Assemble.zip.sha256" -o "$stage/Assemble.zip.sha256" ||
        fail "The download failed. Nothing was changed."
    (cd "$stage" && /usr/bin/shasum -a 256 -c Assemble.zip.sha256 >/dev/null 2>&1) ||
        fail "The download does not match its checksum. Nothing was changed."
    /usr/bin/ditto -x -k "$stage/Assemble.zip" "$stage"
    /usr/bin/codesign --verify --strict "$stage/Assemble.app" || fail "The app is damaged. Nothing was changed."

    if [ -d "$app" ]; then
        mv "$app" "$stage/Previous.app"
    fi
    if ! mv "$stage/Assemble.app" "$app"; then
        if [ -d "$stage/Previous.app" ] && ! mv "$stage/Previous.app" "$app"; then
            trap - EXIT
            fail "The previous app is at $stage/Previous.app."
        fi
        fail "Assemble could not be installed."
    fi

    echo "Installed $app"
    /usr/bin/open "$app"
    echo "Look for the Assemble icon in the menu bar."
}

main
