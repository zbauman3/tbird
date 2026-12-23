# Laya experiment

Can [Laya](https://huggingface.co/convaiinnovations/laya), a small local decision model, turn natural speech into editor commands? This is a Python prototype. It classifies typed text and does not edit anything.

**Answer so far: yes, with fine-tuning.** It is not reliable enough to run every command without a check.

## Try it

From this folder:

```bash
.venv/bin/python try.py
```

It uses the fine-tuned model when there is one. Add `--model models/base` to compare the untrained model.

## How it works

1. `text.py` splits speech into separate commands and reads counts, such as "three words". This is plain code.
2. `engine.py` asks Laya which action is meant, then asks about that action's options. The tree is in `tree.py`.
3. The lowest probability along the path is the confidence. Below 80%, the app would ask. Deleting the whole document always asks.

## Results

Share of phrases where the whole command was right:

| Phrases | Keywords | Laya, untrained | Laya, fine-tuned |
|---|---|---|---|
| `final.txt` (50, scored once) | 74% | 78% | **94%** |
| `fresh.txt` (50) | 68% | 70% | 92% |
| `test.txt` (90, looser wording) | 58% | 71% | 82% |
| `chains.txt` (10, several commands each) | not run | 5 of 10 | 9 of 10 |

- **Speed:** about 95 ms per command on an M1 Pro GPU, for two passes of the model.
- **Confidence helps:** at 80% or higher, the fine-tuned model ran 43 of 50 final phrases with none wrong, and 72 of 90 test phrases with 6 wrong.
- **Framing matters:** passing `{"voice_command": text}` instead of bare text took the untrained model from 47% to 82% on `dev.txt`.
- **Training is cheap:** 11 minutes on a 16 GB M1 Pro, using 1,906 generated commands and training only the top 8 encoder layers.
- **Training data balance matters:** the first run turned "delete it" into "delete the whole document", because the data had too few "delete this/that/it" examples. The second run fixed that.

**How far to trust these numbers:** the same author (Claude) wrote every phrase and the training templates, and the phrases are typed text, not real speech. The first run's mistakes on `test.txt` and `fresh.txt` guided the second run, so only `final.txt` is a clean score for the final model. Phrases from the person who will use the app are the real test.

To score each question in the tree separately, run `.venv/bin/python steps.py`.

## Where it fails

- **Commands outside the tree:** "replace banana with apple" became "delete word" at 76%. "Other" does not reliably catch commands the tree lacks.
- **Ordinary speech that sounds like a command:** "he deleted my number years ago" became "delete selection" at 81%.
- **Undo and redo in loose wording:** "bring back the change I undid" became undo.
- **Some confident mistakes:** "drop the word I just said" chose the current word instead of the previous one at 100%.
- **Two styles at once:** "make the last word bold and italic" only applies bold.
- **Splitting on commas:** "never mind, put it back" is split into two commands.
- **Free text:** Laya only picks from options, so words to insert or replace need another approach.

## Not tested

Real speech or transcription errors, running natively in Swift (there is a community MLX build), and other models such as Apple's on-device model.

## Set up from scratch

`models/` and `.venv/` are not in git. The base model is revision `ed6524f5ce8961e6b8dbd25004fa9b8ac8e80ec5` of `convaiinnovations/laya`. Put its root `config.json`, `rl_agent_config.json`, `model.safetensors`, `encoder/`, and `tokenizer/` in `models/base/`.

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python make_training_data.py
.venv/bin/python train.py --epochs 3
.venv/bin/python evaluate.py phrases/final.txt --model models/tuned
```
