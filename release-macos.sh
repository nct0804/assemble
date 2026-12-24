#!/bin/sh
# Packages the app for download. It is signed ad hoc, because a development certificate names its owner.
set -eu
cd "$(dirname "$0")"
ASSEMBLE_SIGN_IDENTITY=- sh build-macos.sh
# The name has no version, so that links to the latest release and install.sh keep working.
archive="Assemble.zip"
rm -f ".build/$archive"
/usr/bin/ditto -c -k --keepParent .build/Assemble.app ".build/$archive"
cd .build
shasum -a 256 "$archive" | tee "$archive.sha256"
