#!/bin/sh
# Puts a voice model on GitHub as a release, and makes it the one that fetch.sh gets.
#
#   tools/voice-model/publish.sh "Laya 4"    The name of a model in App/VoiceModels
#
# The repository is public, so anyone can download the model afterwards. Needs `gh`, signed in.
# Commit the changed release.txt when it is done.
set -e
cd "$(dirname "$0")"
name="$1"
checksum=$(./pack.sh "$name") || { echo "$checksum"; exit 1; }
tag="voice-model-$(echo "$name" | tr "A-Z " "a-z-")"
# Not the "latest" release, because that should be a version of the app.
gh release create "$tag" work/voice-model.zip --latest=false --title "Voice model: $name" \
    --notes "Understands the voice commands of tbird. tools/voice-model/fetch.sh gets it. Made from Laya by Convai Innovations (Apache 2.0)."
printf '%s\n' "$tag" "$checksum" "$name" > release.txt
echo "Published $name. Now commit tools/voice-model/release.txt."
