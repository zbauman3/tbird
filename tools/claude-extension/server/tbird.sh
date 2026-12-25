#!/bin/sh
# Starts the helper inside tbird, wherever the app is now. That way the extension keeps working when tbird
# moves or is updated. Asking the system for the app does not open it.
app=$(/usr/bin/osascript -l JavaScript -e 'ObjC.import("AppKit")
const app = $.NSWorkspace.sharedWorkspace.URLForApplicationWithBundleIdentifier("com.zbauman3.tbird")
app.isNil() ? "" : app.path.js')
if [ -z "$app" ]; then
    echo "tbird is not on this Mac." >&2
    exit 1
fi
exec "$app/Contents/MacOS/tbird" --assistant-tools
