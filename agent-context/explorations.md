# Explorations

What we learned from experiments: findings, numbers, and useful details. Decisions that come out of them go in [adr.md](adr.md), and open questions go in [backlog.md](backlog.md). Newest first.

## Laya for edit mode commands

- **Date:** 2026-12-23
- **Code:** on the [`explore/laya-poc`](https://github.com/zbauman3/tbird/tree/explore/laya-poc/experiments/laya) branch, in `experiments/laya`. Its README has setup steps and full results. The branch is kept for reference and is not merged into `main`.
- **Led to:** ADR-0006 (use Laya) and ADR-0007 (modal edit mode)

**Question:** can a small local model turn natural speech into editor commands?

**Answer:** yes, with fine-tuning. The prototype classifies typed text in Python and does not edit anything.

### Results

Share of phrases where the whole command was right:

| Phrases | Keywords | Laya, untrained | Laya, fine-tuned |
|---|---|---|---|
| Held back until the end (50) | 74% | 78% | 94% |
| Looser wording (90) | 58% | 71% | 82% |

Accuracy of each question on its own, over 190 phrases with the fine-tuned model:

| Question | Right |
|---|---|
| Which action? | 91% |
| Which text? (selection, word, sentence, ...) | 98% |
| Which one? (previous, current, next, first) | 97% |
| Which style? | 97% |
| Move where? | 97% |
| Move by what? | 100% |

### What this means for the modal design

- **Choosing the action is the weak point.** Once the action is right, the later choices are 97% right or better. Improving that first question should help most, and it is the one a modal design can narrow.
- **Splitting steps does not fix a wrong choice by itself.** Its main benefits are that the user sees the selection before anything changes, and that each step can be undone.
- **Fewer options per state could help, but this is untested.** The prototype has no states: it offered all seven actions every time. In a modal design, Laya would choose only from what makes sense in the current state.
- **Some splitting needs no extra model calls.** The tree already finds the text and the action separately, so plain code can turn "bold the last word" into a select step and a bold step.

### Useful details

- **Label the input.** Passing `{"voice_command": text}` instead of bare text took the untrained model from 47% to 82% on the tuning phrases.
- **Speed:** each model call takes about 45 ms on an M1 Pro GPU. Several questions can share one call.
- **Training is cheap:** 11 minutes on a 16 GB M1 Pro, with 1,906 generated commands, training only the top 8 encoder layers.
- **Balance the training data.** The first run turned "delete it" into "delete the whole document" because it had too few "this/that/it" examples.
- **Keep safety outside the model.** The prototype always asks before deleting the whole document, however sure Laya is.
- **Use plain code for simple parts.** Splitting speech into commands and reading counts, such as "three words", did not need the model.

### Known failures

- **Commands outside the tree** are forced into it: "replace banana with apple" became "delete word" at 76%.
- **Conversation can look like a command:** "he deleted my number years ago" became a delete at 81%.
- **Some mistakes are very confident:** "drop the word I just said" chose the current word at 100%.
- **Undo and redo** get mixed up in loose wording.

### Limits of this test

Claude wrote both the training data and the test phrases, everything was typed instead of spoken, and the test sets are small. The results on looser wording also guided the second training run, so only the held-back set is a clean score. The per-question numbers include all of these phrases. Expect lower numbers with real speech.
