#!/bin/sh
# Trains a new voice model from the current command tree, scores it, and puts it into the app.
#
#   tools/voice-model/build.sh [name]        The name shows up in the app. The default is "Laya".
#
# Set EPOCHS to train for longer. The last model with the same name is kept in work/previous.
set -e
cd "$(dirname "$0")"
name="${1:-Laya}"
kit=../../TbirdKit
phrases="$kit/Tests/VoiceCommandsTests/Phrases"
output="../../App/VoiceModels/$name.layamodel"
[ -d work/base ] || { echo "Run tools/voice-model/laya/setup.sh first."; exit 1; }

echo "1. Turning the command tree into questions"
swift build --quiet --package-path "$kit" --product voice-model -c release
tool="$(swift build --package-path "$kit" -c release --show-bin-path)/voice-model"
"$tool" commands > work/commands.json
python3 make_phrases.py work/commands.json work/training.txt
"$tool" questions work/training.txt > work/questions.jsonl

echo "2. Training"
caffeinate -i work/train/bin/python laya/train.py work/questions.jsonl work/base work/checkpoint --epochs "${EPOCHS:-5}"

echo "3. Converting"
work/convert/bin/python laya/convert.py work/checkpoint "work/$name.layamodel"

echo "4. Scoring"
for model in keywords "$output" "work/$name.layamodel"; do
    [ "$model" = keywords ] || [ -d "$model" ] || continue
    echo "== $model"
    "$tool" score "$model" "$phrases/commands.txt" "$phrases"/natural*.txt | grep right
done

if [ -d "$output" ]; then
    rm -rf work/previous && mkdir work/previous && mv "$output" work/previous/
fi
mv "work/$name.layamodel" "$output"
echo "Done. Build the app to use it. To see each mistake: $tool score $output $phrases/natural.txt"
