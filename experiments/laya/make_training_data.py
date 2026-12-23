"""Generates labeled commands for training. Phrases in the evaluation files are left out.

    .venv/bin/python make_training_data.py
"""
import glob
import json
import random
import re

from tree import ACTION, SLOTS, prune

rng = random.Random(7)
PER_ACTION = {"select": 260, "delete": 420, "format": 440, "move": 340, "undo": 90, "redo": 90, "other": 300}

POSITIONS = {
    "previous": ["the last {u}", "the previous {u}", "the {u} before this", "the {u} I just said", "the {u} I just wrote",
                 "the {u} behind the cursor", "that last {u}", "the prior {u}", "the {u} before the cursor"],
    "current": ["this {u}", "the current {u}", "the {u} I'm on", "the {u} I'm in", "the {u} where the cursor is", "this whole {u}", "the {u} here"],
    "next": ["the next {u}", "the following {u}", "the {u} after this", "the {u} after the cursor", "the {u} ahead", "the {u} coming up"],
    "first": ["the first {u}", "the very first {u}", "the {u} at the top", "the {u} at the very beginning"],
}
MANY = {"previous": ["the last {n} {u}s", "the previous {n} {u}s", "the {n} {u}s before this"],
        "next": ["the next {n} {u}s", "the following {n} {u}s", "the {n} {u}s after this"], "first": ["the first {n} {u}s"]}
WHOLE = ["everything", "all the text", "the whole document", "the entire document", "the whole thing", "all of this text", "the full text", "every word"]
SELECTED = ["this", "that", "it", "the selection", "the selected text", "what I selected", "the highlighted text", "these", "them"]
NUMBERS = ["two", "three", "four", "five", "six", "2", "3", "4"]
STYLES = {
    "bold": ["make {t} bold", "bold {t}", "put {t} in bold", "make {t} darker and heavier", "set {t} to bold", "I want {t} in bold", "turn {t} bold"],
    "italic": ["make {t} italic", "italicize {t}", "put {t} in italics", "set {t} to italic", "I want {t} in italics", "make {t} lean over"],
    "underline": ["underline {t}", "make {t} underlined", "put an underline on {t}", "add an underline to {t}", "draw a line beneath {t}"],
    "heading": ["make {t} a heading", "turn {t} into a heading", "format {t} as a heading", "make {t} a header", "use {t} as the title", "make {t} into a title"],
    "list": ["make {t} a list", "turn {t} into a bulleted list", "put bullets on {t}", "add bullet points to {t}", "format {t} as a list", "bullet {t}"],
    "plain": ["remove the formatting from {t}", "make {t} plain", "clear the formatting on {t}", "make {t} normal again", "take the formatting off {t}",
              "unbold {t}", "take the bold off {t}", "take the italics off {t}", "make {t} regular text", "stop underlining {t}"],
}
BARE_STYLES = {"bold": ["bold please", "make bold", "bold text"], "italic": ["italic", "italics", "italicize"], "underline": ["underline", "underline please"],
               "heading": ["heading", "make a heading"], "list": ["bullets", "bulleted list", "make a list"], "plain": ["plain text", "clear formatting", "no formatting"]}
SELECT = ["select {t}", "highlight {t}", "please select {t}", "grab {t}", "mark {t}", "choose {t}", "pick {t}", "I want {t} selected", "get {t} highlighted"]
DELETE = ["delete {t}", "erase {t}", "remove {t}", "get rid of {t}", "take out {t}", "cut {t}", "scratch {t}", "clear {t}", "I don't need {t}", "wipe {t}",
          "drop {t}", "ditch {t}", "lose {t}", "take {t} out"]
BARE_DELETE = ["delete", "delete now", "erase", "backspace", "remove", "hit delete", "press delete"]
MOVES = {
    "previous": ["go back a {u}", "go back one {u}", "move back a {u}", "back one {u}", "go to the previous {u}", "go to the last {u}", "move left a {u}",
                 "jump to the {u} before this", "previous {u}", "back up one {u}", "move the cursor back one {u}"],
    "next": ["go forward a {u}", "move forward one {u}", "forward one {u}", "go to the next {u}", "move ahead a {u}", "skip to the next {u}", "jump ahead one {u}",
             "move to the following {u}", "next {u}", "move the cursor forward one {u}"],
    "start": ["go to the start of the {u}", "move to the beginning of the {u}", "jump to the start of this {u}", "put the cursor at the start of the {u}",
              "beginning of the {u}", "take me to the beginning of this {u}"],
    "end": ["go to the end of the {u}", "move to the end of this {u}", "jump to the end of the {u}", "put the cursor at the end of this {u}", "end of the {u}",
            "take me to the end of the {u}"],
}
MOVES_MANY = {"previous": ["go back {n} {u}s", "move back {n} {u}s", "back {n} {u}s", "move the cursor left {n} {u}s", "go up {n} {u}s"],
              "next": ["go forward {n} {u}s", "move forward {n} {u}s", "ahead {n} {u}s", "move the cursor right {n} {u}s", "go down {n} {u}s"]}
MOVE_DOCUMENT = {"start": ["go to the very top", "jump to the top", "back to the top", "go to the beginning", "scroll to the top", "top of the page"],
                 "end": ["go to the very bottom", "jump to the bottom", "go to the end", "scroll to the bottom", "down to the end", "end of the page"]}
UNDO = ["undo", "undo it", "undo this", "undo that change", "undo the last thing", "undo the last thing I did", "take it back", "reverse that", "go back to how it was",
        "put it back how it was", "that's not what I wanted", "I didn't mean that", "that was wrong", "oops", "whoops, undo", "cancel that", "undo that edit", "revert that change",
        "roll that back", "no, not that", "bring back what I just deleted", "I shouldn't have done that"]
REDO = ["redo", "redo it", "redo this", "redo that change", "redo my last change", "redo the edit", "reapply that", "apply that again", "undo the undo", "I didn't want to undo that",
        "bring that change back", "put back what I undid", "restore what I undid", "never mind the undo", "I want that change after all", "actually keep that change", "reverse the undo",
        "do the change again", "redo what I just undid"]
PEOPLE = ["my sister", "the doctor", "our neighbor", "my boss", "Sam", "the kids", "my dad", "the teacher", "Alex", "the mechanic"]
OTHER = [
    "{p} called this morning", "I need to call {p}", "tell {p} I'll be late", "send this to {p}", "can you hear me", "{p} is coming over later", "what did {p} say",
    "play some music", "turn the lights off", "set a timer for ten minutes", "how many words is this", "what's on my calendar", "open the settings", "close the window",
    "{p} moved to a new house", "{p} made a bold choice", "I cut the bread for lunch", "{p} was next in line", "the last train leaves at nine", "we marked the date on the calendar",
    "{p} removed the old shelf", "the first day was the hardest", "I highlighted my textbook in college", "{p} dropped the plates", "the end of the movie was sad",
    "we went to the top of the hill", "{p} erased the whiteboard", "he read the whole document out loud", "it was the first time I felt at home", "I forgot my keys again",
    "{p} said the soup was cold", "let's order pizza tonight", "are you ready to go", "just a minute", "the phone is ringing", "come here, {p}", "thank you so much",
    "the weather turned cold", "{p} wrote me a long letter", "save this", "share this with {p}", "check my spelling", "translate this into Spanish", "read this back to me",
    "start a new document", "what does that word mean", "the garden looks lovely this spring", "I paid the bill last week", "{p} left the door open", "good morning",
    "{p} selected a nice wine", "I deleted that app", "we moved the table outside", "the title of the book was long", "I made a list for the store", "{p} is a man of few words",
    "that sentence made me laugh", "I had to go back for my coat", "{p} went to the end of the street", "the judge read the sentence", "everything is fine", "it was a normal day",
    "we were next to the lake", "{p} cut the cake", "this is the last one", "I changed my mind about the trip", "he underlined how important it was", "{p} left at the start of June",
]
LEAD = ["", "", "", "", "", "um ", "okay ", "please ", "can you ", "could you ", "now ", "uh ", "I'd like you to "]
TAIL = ["", "", "", "", "", "", " please", " for me", " now"]


def target(choices):
    """Returns (words, slots) for a random piece of text."""
    kind = rng.choice(choices)
    if kind == "selection":
        return rng.choice(SELECTED), {"target": "selection"}
    if kind == "document":
        return rng.choice(WHOLE), {"target": "document"}
    unit, position = rng.choice(["word", "sentence", "paragraph"]), rng.choice(list(POSITIONS))
    if position in MANY and rng.random() < 0.25:
        words = rng.choice(MANY[position]).format(n=rng.choice(NUMBERS), u=unit)
    else:
        words = rng.choice(POSITIONS[position]).format(u=unit)
    return words, {"target": unit, "position": position}


def example(action):
    if action == "select":
        words, slots = target(["unit"] * 6 + ["document"])
        return rng.choice(SELECT).format(t=words), slots
    if action == "delete":
        if rng.random() < 0.05:
            return rng.choice(BARE_DELETE), {"target": "selection"}
        # "Delete it" must never become "delete everything", so the two get plenty of examples each.
        words, slots = target(["unit"] * 4 + ["document"] + ["selection"] * 3)
        return rng.choice(DELETE).format(t=words), slots
    if action == "format":
        style = rng.choice(list(STYLES))
        if rng.random() < 0.12:
            return rng.choice(BARE_STYLES[style]), {"style": style, "target": "selection"}
        words, slots = target(["unit"] * 5 + ["document"] + ["selection"] * 4)
        return rng.choice(STYLES[style]).format(t=words), {"style": style, **slots}
    if action == "move":
        where = rng.choice(list(MOVES))
        if where in MOVE_DOCUMENT and rng.random() < 0.35:
            return rng.choice(MOVE_DOCUMENT[where]), {"where": where, "unit": "document"}
        unit = rng.choice(["word", "sentence", "paragraph"] + (["document"] if where in MOVE_DOCUMENT else []))
        if where in MOVES_MANY and rng.random() < 0.3:
            return rng.choice(MOVES_MANY[where]).format(n=rng.choice(NUMBERS), u=unit), {"where": where, "unit": unit}
        return rng.choice(MOVES[where]).format(u=unit), {"where": where, "unit": unit}
    return rng.choice({"undo": UNDO, "redo": REDO, "other": OTHER}[action]).format(p=rng.choice(PEOPLE)), {}


def normal(text):
    return re.sub(r"[^a-z0-9 ]", "", text.lower()).strip()


held_out = {normal(line.split(" => ")[0]) for path in glob.glob("phrases/*.txt") for line in open(path) if " => " in line}
seen, rows, skipped = set(), [], 0
for action, wanted in PER_ACTION.items():
    made = tries = 0
    while made < wanted and tries < 50000:
        tries += 1
        text, slots = example(action)
        if action != "other":
            text = rng.choice(LEAD) + text + rng.choice(TAIL)
        if normal(text) in held_out:
            skipped += 1
            continue
        if text in seen:
            continue
        seen.add(text)
        made += 1
        if rng.random() < 0.3:
            text = text[0].upper() + text[1:] + rng.choice([".", ".", "?" if text.startswith(("can", "could")) else "."])
        slots = prune(action, slots)
        questions = {"action": ACTION, **{name: SLOTS[action][name] for name in slots}}
        rows.append({"state": {"voice_command": text}, "questions": questions, "expected": {"action": action, **slots}})
    print(f"{action}: {made}")
rng.shuffle(rows)
with open("models/train.jsonl", "w") as f:
    f.writelines(json.dumps(row) + "\n" for row in rows)
print(f"{len(rows)} commands, {sum(len(r['questions']) for r in rows)} questions, {skipped} skipped for matching an evaluation phrase")
for row in rows[:8]:
    print("  ", row["state"]["voice_command"], "=>", row["expected"])
