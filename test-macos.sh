#!/bin/sh
# Builds the app with its offline tests and runs them. Nothing is sent, and no real sessions are read.
set -eu
cd "$(dirname "$0")"
mkdir -p .build
swiftc -D TESTING -module-cache-path .build/modules ./*.swift -o .build/DesktopTests
.build/DesktopTests
