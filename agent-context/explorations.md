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

## Laya inside the app

- **Date:** 2026-12-23

We rewrote Laya's network in plain PyTorch, converted it to Core ML, and measured it from Swift on an M1 Pro. The rewrite gave the same answers as the original.

| Weights | Size | 128 tokens | 384 tokens | Largest score difference |
|---|---|---|---|---|
| 16-bit, on the GPU | 804 MB | 33 ms | 78 ms | 0.02 |
| 8-bit, on the GPU | 403 MB | 51 ms | 137 ms | 0.64 |
| 8-bit, on the CPU | 403 MB | 74 ms | 172 ms | not measured |

- **We use 16-bit weights on the GPU.** 8-bit weights halve the size, but are slower and less exact.
- **The Neural Engine is not usable:** it was still preparing the model after 100 seconds.
- **The first answer is slow,** up to about 2 seconds, so the app warms the model up in the background.
- **Switching the input length costs about a second every time.** The questions of one command differ in length, so we pad all of them to 384 tokens. A model for each length would also avoid this, but each one takes another 800 MB of memory.
- **Later we found a better way:** one file with a function for each length. Switching costs nothing, and the file has the weights only once. In memory, each length still has its own copy of 0.8 GB (ADR-0031).
- **Core ML Tools has no version for Python 3.14** and needs an older PyTorch, so converting has its own Python environment.

### The first trained models

- **Date:** 2026-12-24

Scores as in the app, where the keyword matcher answers phrases that use only listed wordings. "Wrong" means that tbird would act wrongly without asking first.

| Model | `commands.txt` (220) | `natural.txt` (96) | Asks below |
|---|---|---|---|
| Keywords only | 100% | 19%, 6 wrong | 0.8 |
| 1: about 85% right on its own training questions | 89%, 8 wrong | 54%, 3 wrong | 0.7 |
| 2: trained longer, rare questions repeated | 91%, 13 wrong | 66%, 11 wrong | 0.7 |
| 3: more named things, "this line" labelled correctly | 96%, 4 wrong | 65%, 4 wrong | 0.8 |

- **The app uses model 3.** At 0.8 it also asks about 16 of the 62 loose phrases that it gets right. A loose phrase takes about 0.3 s.
- **Two of the 4 wrong loose phrases are harmless:** they carry an extra count of 1. The other two are "paste just the words, no styling", which also clears the formatting, and "shout the last word in capitals", which capitalizes only the first letter.
- **Model 3 fixed the dangerous mistakes** ("delete the title" deleted a letter), but did not get better at loose wordings. More varied paraphrases are the likely next step, best taken from real use.
- **The numbers are a little too good.** We chose the limit of 0.8 and the topics of the last training phrases after seeing these results, and Claude wrote all the phrases.
- **Still weak:** checklists ("tick it"), the clipboard in other words, "that word can go", and requests that tbird cannot do ("print this out").

### Better descriptions, and model 4

- **Date:** 2026-12-24

Each cell shows how many are right, and how many are wrong without asking first. `natural-2.txt` and `natural-3.txt` are new, and `natural-3.txt` was kept out of all decisions about training. Everything asks below 0.8.

| | `commands.txt` (263) | `natural.txt` (96) | `natural-2.txt` (91) | `natural-3.txt` (81) | All natural (268) |
|---|---|---|---|---|---|
| Model 3 | 252 of 261, 3 wrong | 62, 4 wrong | 71, 9 wrong | 46, 5 wrong | 67%, 18 wrong |
| Model 3, better descriptions of the commands | 252, 4 wrong | 67, 5 wrong | 73, 6 wrong | 50, 3 wrong | 71%, 14 wrong |
| Model 4 | 256, 1 wrong | 76, 5 wrong | 78, 6 wrong | 57, 4 wrong | 79%, 15 wrong |

- **The app used model 4 from then on.** It continued from model 3 for 2 more epochs, with 4,941 phrases instead of 3,399. That took 96 minutes on the M1 Pro.
- **Better descriptions helped without any training,** so try them first.
- **More epochs are not the next step.** Model 4 gets about 97% of its own training questions right, but 79% of loose wordings that it never saw. It lacks variety in the phrases, not training time.
- **In 6 of the 15 wrong answers the command is right,** and only a detail differs, such as an extra count of 1.
- **Still weak:** redo in other words, "last couple of", strikethrough in other words, "clipboard", and ordinary sentences that are not commands.
- **The numbers are still a little too good,** because Claude wrote all the phrases. Real ones have to come from the person who uses it.

### More variety, and model 6

- **Date:** 2026-12-29

Right, and wrong without asking first. Both models had the same plain code around them. `natural-4.txt` is new. Everything asks below 0.8.

| | `commands.txt` (339) | `natural.txt` (96) | `natural-2.txt` (91) | `natural-3.txt` (81) | `natural-4.txt` (100) | All natural (368) |
|---|---|---|---|---|---|---|
| Model 4.1 | 330, 3 wrong | 80, 2 wrong | 83, 3 wrong | 60, 2 wrong | 86, 4 wrong | 84%, 11 wrong, 32 needless questions |
| Model 6 | 334, 2 wrong | 88, 0 wrong | 85, 4 wrong | 67, 5 wrong | 93, 1 wrong | 90%, 10 wrong, 15 needless questions |

- **The app uses model 6** (ADR-0052). It continued from model 5.1 for 2 more epochs, with 10,108 phrases instead of about 5,000. That took 147 minutes on the M1 Pro, with other work going on.
- **Variety helped, as model 4 suggested.** New are descriptions that are no commands ("gold statue"), words to look for that also mean something to an editor ("small table"), and many more sentences that are not commands.
- **It learned what it was meant to.** Without the shortcuts of plain code, it got 13 of 13 such phrases right, and model 4.1 got 8.
- **Being less sure of itself helped, too.** Training now doubts its answers a little (`--smoothing`), and sets how sure it is with wordings that it never learned (`--held-out`). Model 5.1 had more right than 4.1, but was too sure when it was wrong.
- **Asking below 0.9 instead** would save 2 wrong answers, and cost 8 needless questions.
- **Plain code did as much as the training.** On the same evening, rules for numbers, negations, and so on took model 4.1 from 291 to 309 right, and from 21 to 11 wrong (ADR-0051). About 3 of these come from correcting what the test phrases expected. The mistakes in all four sets were seen while writing them, so the next comparison needs new phrases.

## Apple's speech recognizers

- **Date:** 2026-12-24

We played recordings of the system voice at normal speed: 11 commands with pauses, and a short letter. Real voices will do worse.

| Recognizer | Commands | Writing |
|---|---|---|
| `SpeechTranscriber` | Missed "delete that" and the first word | Every word right, with punctuation, one sentence at a time |
| `DictationTranscriber` | Ran two commands together, and heard "on" for "unbold" | Every word right, but the whole letter arrived at the end |
| `DictationTranscriber`, with hints and a pause of 0.7 s | All 11 usable. "make it a heading" lost its "a" | Cut a sentence in two |

- **Ending phrases ourselves only works with `DictationTranscriber`.** `SpeechTranscriber` loses most words when it is told to finish early.
- **Ending a phrase early costs the start of the next one:** after `finalize(through:)`, the recognizer forgets about a second more than it was told to. "Undo" became "do", and "dictation mode" became "patient mode". So another recognizer, which is always ready, takes over and hears that second again.
- **`fastResults` matters:** without it, `SpeechTranscriber` delivers a sentence 2 to 3 seconds after it was said. With it, about 1 second.
- **Hints are not free:** each phrase adds about 8 ms before listening can start. With all 700 wordings of the command tree, that was over 5 seconds.
- **Finishing after a long silence can add a "no"** that nobody said. tbird never does that while listening.
- **It sometimes repeats the first word** ("select select last word"), so repeated words in commands are merged.

### Phrases for pausing

- **Date:** 2026-12-24

"Resume listening", "stop listening", and "keep listening" were right for all six system voices. "Pause listening" was right for five, and became "who listening" once. "Start listening" was right for five, too, but became "stop listening" once, so "resume listening" is the one to suggest. Single words, such as "unpause", were often joined to the next phrase.

After other talk and a pause of 0.9 s, the settings for commands lost the start of "resume listening" for three of three voices, because they end phrases early. The settings for dictation were right for all six, so they are used while paused. "I should resume listening to that album" never counted.

### Turning bold and italic off

- **Date:** 2026-12-24

How many of six system voices were heard right, in command mode:

| Wording | Right | Otherwise |
|---|---|---|
| remove italics | 6 | |
| no italics | 5 | "no Alex" |
| unitalicize | 3 | "italicize", which does the opposite |
| remove bold | 4 | "remove bald", "remove old" |
| no bold | 4 | "low ball" |
| unbold | 3 | "I'm bored", "unboiled" |
| turn off bold | 2 | "turn up volume", "turn off phone" |

For half of the voices, the recognizer writes "next line" as a line break, in command mode, too. So "go down" is the safer command.

### Names for dictation mode

- **Date:** 2026-12-24

Six system voices, in command mode. "Dictation mode" was heard right by all six, and so were "text mode", "typing mode", and "start writing". "Speech mode" became "sleep mode" or "speed mode" for three. "Write mode" was right for two at most, and became "ride mode", "write vote", "write those", or "write a word". "Right align" was never right: it became "write a line" or "ride a line". "Align right" was better, but also became "a line right" and "the line ride".

### Which recognizer to write with

- **Date:** 2026-12-24

Up to six system voices, with sound at normal speed. Times are from the end of the word or phrase. Real voices still have to be tried.

| | `SpeechTranscriber` | `DictationTranscriber`, with punctuation |
|---|---|---|
| Words appear | In bursts, about 1 s apart | One by one, after about 0.3 s |
| Marks said by themselves | Often lost, or joined to a sentence | All there, at pauses of 1, 1.4, and 1.9 s, as characters |
| Sentence ends in longer passages | Nearly all | About half |
| "Start commands" by itself | Buried in a longer sentence for 4 of 6 voices | Right for all 6 |

- **Do not end dictated text early.** `finalize` loses short words that are said at the same moment. After a pause of 1 s it lost marks in most runs. If it is needed, end at the last heard word (`range.end`): `nil` cuts into a word that has just begun.
- **The first sound after an early end can get lost.** "Start commands" 0.9 s after "scratch that" became "dark commands".
- **Word times only come with final results.** Unfinished ones have one range for everything.
- **Punctuation can come late:** a period by itself after the sentence, or at the start of the next phrase.
- **"Scratch that" and the mode phrases were right for all six voices.** "Undo" was right for the three natural ones. The others gave "I knew" or "a new", which are too common in text to accept. "Hey tbird" never worked.
- **A sentence of 25 s without a pause** arrived whole.

### Dictation without added punctuation

- **Date:** 2026-12-28

Four system voices, with pauses of up to 9 s in and between sentences, and marks said by name.

| | Punctuation | Words appear |
|---|---|---|
| `DictationTranscriber`, with `.punctuation` | At some sentence ends. Also "home., and", "it??", and "home.." beside marks or after a pause | After about 0.3 s |
| `DictationTranscriber`, without it | Only what was said, for all voices | The same |
| `SpeechTranscriber` | At every pause: "walking through. A forest that was dark, and winding." No option against it | In bursts, about 1 s apart |

- **The option only changes punctuation.** Words, times, and when text is final were the same with and without it. Marks that are said still arrive as characters.
- **`.shortForm` and `.atypicalSpeech` changed nothing** for these voices. Whether `.atypicalSpeech` helps needs real voices.
- **Without `.frequentFinalization`, nothing was final** until the recording ended.
- **After a pause, it goes on in lowercase.** Only a new recognizer starts with a capital, as after "scratch that" or "dictation mode".

### Switching modes without pauses

- **Date:** 2026-12-26

"We went to the lake. Command mode. Bold. Dictation mode. And then we had lunch by the water", as one passage from the system voices. Before, all of it became text for the three voices tried, because mode phrases needed 0.3 s of silence on both sides. Now a recognizer stops right at a mode phrase, and the one for the other mode hears the rest again.

- **Modes and text were right in all 15 recordings with little noise:** normal speed, fast speech, pauses of 0.5 and 0.9 s, and several commands in a row. With loud hiss, the mode changed and the text was kept for 8 of 9 voices, but "bold" itself was misheard for 5.
- **Word times are not exact.** The recognizer stretches a word over a short silence, and over the start of the next word. So `RecentSound` looks for the silence in the sound itself.
- **Real stops were at least 0.22 s, and the silence inside "like command" up to 0.14 s.** The limit is 0.18 s.
- **"Bold" is easy to mishear:** "Dialed" and "boil" with one voice, however long the pauses.

### Spoken punctuation

- **Date:** 2026-12-24

We played recordings of three to six system voices, with marks said by name.

- **`SpeechTranscriber` (writing) mostly writes the name**, and adds its own punctuation around it: "thanks for the gift exclamation point." and "bring milk, new line, bread". A comma comes before nearly every "new line".
- **Now and then it writes the mark itself:** "Dear Sam comma" became "Dear Sam,". It also left out "open quote" with two of three voices, so tbird never sees it.
- **`DictationTranscriber` (commands) mostly writes the character:** ",", "?", a line break. Some stay words, such as "period" and "exclamation point", so tbird understands both.
- **"Comma" was misheard with some voices** ("Kama", "combo", "carbo"). Giving `SpeechTranscriber` a list of words to expect changed nothing. Real voices still have to be tried.

## Tables in the text view

- **Date:** 2026-12-23
- **Branch:** `explore/tables`, in `experiments/tables/`. Kept for reference, not merged

We compared the system's text tables with a table view of our own placed inside the text.

- **System tables on TextKit 1** drew correctly, with borders, cell color, padding, and wrapping. Typing in a cell kept it in the table, and one selection covered text and cells.
- **System tables on TextKit 2** do not work. A text view that started on TextKit 2 switched itself to TextKit 1 once it held a table.
- **Our own table view on TextKit 2** keeps each cell's text outside the main text. Searching the main text does not find words in cells, and selection, undo, and spelling would all need custom work. The prototype did not draw the table (it showed a file icon), and we did not pursue it because of the first problem.
- **Speed** is not a reason to prefer TextKit 2 here. With about 630,000 characters, a keystroke took about 7 ms on TextKit 1 and 11 ms on TextKit 2.
