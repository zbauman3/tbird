#!/bin/sh
# Packs a voice model for a GitHub release, into tools/voice-model/work/voice-model.zip.
#
#   tools/voice-model/pack.sh "Laya 4"       The name of a model in App/VoiceModels
#
# Uploads nothing. publish.sh does that.
set -e
cd "$(dirname "$0")"
name="$1"
model="../../App/VoiceModels/$name.layamodel"
[ -n "$name" ] && [ -f "$model/settings.json" ] || { echo "There is no model named \"$name\" in App/VoiceModels."; exit 1; }
# The license of Laya asks for a copy of it, and for a note about what was changed.
cp laya/LICENSE laya/NOTICE "$model/"
rm -f work/voice-model.zip
ditto -c -k --norsrc --keepParent "$model" work/voice-model.zip
# GitHub allows less than 2 GiB for each file.
[ "$(stat -f %z work/voice-model.zip)" -lt 2147483648 ] || { echo "The packed model is too large for a GitHub release."; exit 1; }
shasum -a 256 work/voice-model.zip | cut -d " " -f 1
