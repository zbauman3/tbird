#!/bin/sh
# Gets the voice model that belongs to this version of the source, and puts it into App/VoiceModels.
# release.txt says which one: its release on GitHub, its checksum, and its name. Safe to run again.
set -e
cd "$(dirname "$0")"
[ -f release.txt ] || { echo "No voice model was published yet. To make one, see tools/voice-model/README.md."; exit 1; }
{ read -r tag; read -r checksum; read -r name; } < release.txt
models=../../App/VoiceModels
[ ! -d "$models/$name.layamodel" ] || { echo "$name is already there."; exit 0; }
# VOICE_MODEL_URL is for trying this out without GitHub.
url="${VOICE_MODEL_URL:-https://github.com/zbauman3/tbird/releases/download/$tag/voice-model.zip}"
folder=$(mktemp -d "$models/.fetching.XXXXXX")
trap 'rm -rf "$folder"' EXIT
echo "Getting $name (about 750 MB)"
curl --fail --location --progress-bar --output "$folder/voice-model.zip" "$url"
echo "$checksum  $folder/voice-model.zip" | shasum -a 256 --check --quiet || { echo "The download is damaged, or not the expected model. Nothing was changed."; exit 1; }
ditto -x -k "$folder/voice-model.zip" "$folder"
mv "$folder/$name.layamodel" "$models/"
echo "Done. Build the app to use it."
