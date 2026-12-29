# Voice models

Makes the models that understand tbird's voice commands. Retrain after the command tree changes, after collecting phrases from real use, or to try a different model.

## Make a model

```bash
tools/voice-model/laya/setup.sh
```

```bash
tools/voice-model/build.sh
```

The first one is only needed once and gets about 3 GB. The second one trains (about 3 hours on a 16 GB M1 Pro, so let it run overnight), converts, scores the new model next to the one in use, and puts it into `App/VoiceModels`. Then build the app. The model it replaced is kept in `work/previous`.

To continue from the last model instead of starting over, run `laya/train.py` with `work/checkpoint` in place of `work/base`, a new output folder, and `--epochs 2`. Add `--held-out work/held-out.jsonl`, as in `build.sh`: the wordings in there are not learned, but decide how sure the model may be of its answers. Without them it is too sure of itself, and asks too rarely.

To try a model beside the current one, give it a name: `build.sh "Laya 5"`. Both then show up in Help > Developer Tools > Voice Model, and the highest number is used unless another one was chosen. Give every model that others will use its own number, because the About window shows the name.

## Keep a model on GitHub

Models are too large for git, so each one is a file in its own GitHub release, and `release.txt` says which one belongs to this version of the source.

- **Get it,** for example after a fresh clone: `tools/voice-model/fetch.sh`. It checks the checksum before it changes anything.
- **Publish a new one:** `tools/voice-model/publish.sh "Laya 5"`, then commit `release.txt`. The repository is public, so the model will be, too. Never publish a model that was trained on private phrases.
- `pack.sh` only makes the file and prints its checksum. It adds the license of Laya, which has to go along.


## How it fits together

| Step | What does it | Depends on |
|---|---|---|
| 1. Phrases with their meaning | `make_phrases.py` and `phrases/` | The command tree |
| 2. Questions with answers | `voice-model questions` | The command tree |
| 3. A trained model | `laya/train.py` | Laya |
| 4. A model folder for the app | `laya/convert.py` | Laya |
| 5. A score | `voice-model score` | Nothing: works for every model |

**Phrases and questions do not depend on any model.** A phrase looks like `delete the last word => change.delete | word last`, the same as in the test phrases. In step 2, the app's own reader reads each phrase with the right answers at hand and writes down what it was asked. So questions always match what the app will ask, even after the tree or the reader changes.

`voice-model` is a command-line tool in `TbirdKit`. Run it without arguments to see what it can do. `ask` shows how a model reads one phrase, step by step.

## Improve a model

Changing the phrases helps most. All of them are plain text.

- **From real use:** in Simulate Speech, use Copy Log. Correct the meanings, remove anything private, and save the lines as `phrases/real-<something>.txt`. They are used as they are, and are worth more than made-up ones. Keep some for `natural.txt`, and never use a phrase in both.
- **Other ways to say a command:** add them to `phrases/paraphrases.txt`.
- **Things that are not commands:** add them to `phrases/other.txt`.
- **New commands** are covered by their wordings in the tree without any work here. `build.sh` names the ones that have no paraphrases yet.

Look at how the command tree describes the choices, too (the third text of each node in `VoiceCommands/Commands`). The model reads these descriptions, so they should name what people ask for. Better ones helped even without training. `command.change` is close to the length limit, and `voice-model` stops with `questionTooLong` when it is over.

When a model gets a phrase wrong, add several *similar* phrases, not that phrase itself. Otherwise you cannot tell whether it learned anything.

### Reading the score

- `commands.txt` has the listed wordings. Expect a high score.
- `natural.txt`, `natural-2.txt`, `natural-3.txt`, and `natural-4.txt` have loose wordings that are never trained on. **These are the numbers to compare models by.** Decide what to train on by the mistakes in the first two. They also set how sure a model may be, so only the last two are a fair test. Only look at their totals, so that they stay one. Phrases that use only listed wordings do not reach the model, as in the app. Set `MODEL_ONLY=1` to send them, too.
- **✗ means wrong without asking.** These matter most, because the app acts on them. `·` means wrong, but the app did nothing or asked first.
- `ASK_BELOW` in `laya/settings.py` decides when the app asks. Raise it for fewer ✗ and more questions. "Right, but asks first" counts the questions that were not needed.

## Replace the model

**Input lengths:** `laya/settings.py` lists them. Each one is a function of its own in the Core ML file. The file has the weights only once, but each length takes another 0.8 GB of memory. Do not use one network with flexible lengths instead: Core ML then needs about a second for each switch.

**With another version of Laya:** change the revision in `laya/setup.sh`. If its input changed, update `LayaModel.swift` and `laya/settings.py` together, and raise the format number in both.

**With something else entirely:**

1. Train it on `work/questions.jsonl`. Each line has a question with its choices, a text, and the answer. No answer means that no choice fits.
2. Add a Swift module with a type that follows `DecisionModel` (see `TbirdKit/Sources/Decisions/DecisionModel.swift`). It can run in the app, in another process, or on a server.
3. Add it in the two places that list models: `App/Sources/VoiceModels.swift` for the app, and `reader` in `TbirdKit/Sources/VoiceModelTool/main.swift` for scoring.
4. Give it its own folder beside `laya/`, and compare scores before switching.

Nothing in the command tree, the editor, or the interface has to change.
