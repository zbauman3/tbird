#!/bin/sh
# Makes tools/claude-extension/icon.png from the app icon. The README and the extension for Claude Desktop
# show it. Also makes the icon for development. Run this after changing App/AppIcon.icon.
set -e
cd "$(dirname "$0")/.."
tools/make-development-icon.py
composer="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
"$composer" App/AppIcon.icon --export-image --output-file tools/claude-extension/icon.png \
    --platform macOS --rendition Default --width 512 --height 512 --scale 1 > /dev/null
