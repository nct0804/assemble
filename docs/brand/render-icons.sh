#!/bin/sh
set -eu
cd "$(dirname "$0")"

temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
iconset="$temp/Contextcrew.iconset"
mkdir "$iconset"

for size in 16 32 128 256 512; do
    retina=$((size * 2))
    rsvg-convert --width "$size" --height "$size" icon.svg -o "$iconset/icon_${size}x${size}.png"
    rsvg-convert --width "$retina" --height "$retina" icon.svg -o "$iconset/icon_${size}x${size}@2x.png"
done

iconutil -c icns "$iconset" -o "$temp/Contextcrew.icns"
rsvg-convert --format pdf --width 18pt --height 18pt menu.svg -o "$temp/MenuMark.pdf"
cp "$temp/Contextcrew.icns" "$temp/MenuMark.pdf" .
