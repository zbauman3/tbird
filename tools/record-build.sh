#!/bin/sh
# Writes down which commit a build was made from. Xcode runs this in every build, and the About window
# shows the result. It reads the whole repository, which the sandbox for build scripts does not allow, so
# the app target turns that off. The argument is the property list to write.
set -e
cd "$(dirname "$0")/.."
rm -f "$1"
write() { /usr/libexec/PlistBuddy -c "Add :$1 $2 $3" "$plist" > /dev/null; }
plist="$1"
commit=$(git rev-parse --short=7 HEAD 2>/dev/null) || commit=""
write Commit string "$commit"
# Without git, for example in a downloaded archive of the source, only the version is known.
[ -n "$commit" ] || exit 0
write Date string "$(git log -1 --format=%cs)"
if [ -n "$(git status --porcelain)" ]; then write HasChanges bool true; else write HasChanges bool false; fi
