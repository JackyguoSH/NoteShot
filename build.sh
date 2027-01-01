#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="${DEST:-outputs}/NoteShot.app"
a="$app/Contents"
mkdir -p work/cache "$a/MacOS" "$a/Resources"
cp -R assets/. "$a/Resources/"
cp Info.plist "$a/"
export MACOSX_DEPLOYMENT_TARGET=26.0
swiftc -O -module-cache-path work/cache -file-prefix-map "$PWD"=. main.swift Preview.swift History.swift Exports.swift -o "$a/MacOS/NoteShot"
strip -x "$a/MacOS/NoteShot"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
