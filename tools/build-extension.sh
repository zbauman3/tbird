#!/bin/sh
# Packs tools/claude-extension into a file that Claude Desktop installs when it is opened. Xcode runs
# this in every build, and tbird > AI Access > Add to Claude Desktop… opens the result.
# The arguments are the file to write and the version of tbird.
set -e
cd "$(dirname "$0")/claude-extension"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cp -R server icon.png "$folder"
sed "s/\"VERSION\"/\"$2\"/" manifest.json > "$folder/manifest.json"
rm -f "$1"
cd "$folder"
/usr/bin/zip -q -X -r "$1" manifest.json icon.png server
