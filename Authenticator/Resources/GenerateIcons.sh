#!/bin/bash -ex

if [ -z $SOURCE_ROOT ]; then
  echo "Missing SOURCE_ROOT" 1>&2
  exit 1
fi

RESOURCES="${SOURCE_ROOT}/Authenticator/Resources"
ICONSET="${RESOURCES}/Images.xcassets/AppIcon.appiconset"

hash rsvg-convert 2>/dev/null || { echo >&2 "Icon generation requires rsvg-convert (librsvg). Using existing icons instead."; exit 0; }
hash pngcrush 2>/dev/null || { echo >&2 "Icon generation requires pngcrush. Using existing icons instead."; exit 0; }

# Render one 1024 px icon per appearance; Xcode makes the smaller sizes.
# `pngcrush -c 2` saves plain RGB, because App Store icons must not have an alpha channel.
render() {
  rsvg-convert -w 1024 -h 1024 "$1" -o "$2.tmp.png"
  pngcrush -q -rem alla -c 2 "$2.tmp.png" "$2"
  rm "$2.tmp.png"
}

render "${RESOURCES}/Icon.svg" "${ICONSET}/Icon-1024.png"
render "${RESOURCES}/Icon-Dark.svg" "${ICONSET}/Icon-1024-Dark.png"
render "${RESOURCES}/Icon-Tinted.svg" "${ICONSET}/Icon-1024-Tinted.png"
