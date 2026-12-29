"""Makes the training phrases, in the format of the test phrases ("phrase => command").

    python3 make_phrases.py commands.json training.txt

They come from three places:
- the wordings in the command tree, so new commands are covered without any work here
- phrases/paraphrases.txt and phrases/other.txt, for how people really talk
- every phrases/real*.txt, with corrected phrases from real use, which are kept as they are

Nothing here depends on a particular model. Test phrases are left out.
"""
import json
import random
import re
import sys
from pathlib import Path

HERE = Path(__file__).parent
TESTS = HERE.parents[1] / "TbirdKit/Tests/VoiceCommandsTests/Phrases"
FROM_TREE, PER_WORDING = 5, 5  # How many phrases each command gets from the tree, and each paraphrase makes.
BARE = 250  # How many descriptions that are not commands, such as "gold statue".
rng = random.Random(7)

UNITS = ["word"] * 4 + ["sentence"] * 4 + ["paragraph"] * 3 + ["character"]
NUMBERS = ["two", "three", "four", "five", "six", "2", "3", "4", "10"]
POSITIONS = {
    "previous": ["the previous {u}", "the {u} before this", "the {u} I just said", "the {u} I just wrote", "the prior {u}", "the {u} before the cursor", "the preceding {u}"],
    "current": ["this {u}", "the current {u}", "the {u} I'm on", "the {u} where the cursor is", "this whole {u}", "this {u} here", "the {u} I am in"],
    "next": ["the next {u}", "the following {u}", "the {u} after this", "the {u} after the cursor", "the {u} ahead", "the {u} coming up"],
    "first": ["the first {u}", "the very first {u}", "the opening {u}"],
    "last": ["the last {u}", "the final {u}", "the very last {u}", "last {u}"],
}
MANY = {"previous": ["the previous {n} {u}s", "the {n} {u}s before this"], "next": ["the next {n} {u}s", "the following {n} {u}s", "the {n} {u}s after this"],
        "first": ["the first {n} {u}s"], "last": ["the last {n} {u}s", "last {n} {u}s", "the final {n} {u}s"], "": ["{n} {u}s"]}
WHOLE = ["everything", "all the text", "the whole document", "the entire document", "the whole thing", "all of it", "the full text", "every single word"]
SELECTED = ["this", "that", "it", "these", "them", "the selection", "the selected text", "what I selected", "all of this", "all of these", "this text", "this bit"]
LARGER = {"character": ["word", "sentence"], "word": ["sentence", "paragraph", "document"], "sentence": ["paragraph", "document"], "paragraph": ["document"]}
NAMED = ["the word {x}", "{x}", "{x}", "the part about {x}", "the phrase {x}", "where it says {x}"]
# Parts of a document that a command cannot find by itself yet.
PARTS = ["the heading", "the title", "that heading", "this heading", "the subtitle", "the list", "this list", "the second bullet", "the footnote", "the introduction", "the last section",
         "the link", "the date at the top", "the caption", "the greeting", "the signature", "the quote", "the first heading", "the address", "the ending", "the page"]
LINES = {"current": ["this line", "the current line", "the line I'm on"], "last": ["the last line", "the final line"], "previous": ["the previous line", "the line before this"],
         "next": ["the next line", "the line after this"], "first": ["the first line"], "": ["the line"]}
# Many different ones, so that the model learns what naming something looks like, and not these words.
THINGS = ["apple", "Monday", "my sister", "the garden", "New York", "coffee", "summer", "hello there", "the river", "doctor", "birthday", "blue sky", "John", "kitchen", "thank you", "tomorrow",
          "my name", "chocolate cake", "Texas", "the meeting", "elephant", "however", "seven o'clock", "grandma", "the red car", "potato", "umbrella", "Christmas", "the dog", "piano", "window",
          "because", "yesterday", "Paris", "good morning", "the weather", "orange juice", "bicycle", "Emily", "the hospital", "sunshine", "dinner", "Friday night", "mountain", "the old house",
          "very", "important", "dear Susan", "sincerely", "lemon", "train station", "the neighbors", "pencil", "library", "October", "suddenly", "the baby", "butterfly", "carpet", "honestly",
          "ice cream", "the beach", "Robert", "medicine", "airplane", "garage", "maybe", "the wedding", "tiger", "spoon", "snow", "the school bus", "guitar", "Canada", "wonderful", "socks",
          "the phone number", "cheese", "forest", "the end result", "always", "pumpkin", "Dr. Miller", "the budget", "candle", "happy", "the lake house", "strawberry", "newspaper", "although"]
# For made-up things such as "small wooden table". Their words often mean something to an editor, too, so that the model
# learns to tell words to look for from what to do with them.
LOOKS = ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "brown", "gray", "black", "white", "gold", "golden", "silver", "bronze", "beige", "crimson", "navy", "violet",
         "small", "large", "big", "tiny", "huge", "little", "long", "short", "tall", "wide", "narrow", "thin", "thick", "heavy", "light", "bold", "plain", "normal", "regular", "double", "single", "high", "low",
         "old", "new", "wooden", "broken", "empty", "shiny", "quiet", "lazy", "hungry", "round", "square", "warm", "cold", "dirty", "clean", "bright", "dark", "crossed", "numbered", "marked", "right", "left"]
NOUNS = ["statue", "truck", "hat", "door", "bird", "house", "dress", "man", "woman", "boy", "girl", "dog", "cat", "horse", "river", "bottle", "box", "lamp", "chair", "table", "shoes", "coat", "ring", "coin", "boat",
         "bridge", "tree", "flower", "apple", "cake", "cup", "curtain", "blanket", "candle", "bicycle", "car", "bus", "train", "road", "hill", "castle", "tower", "garden", "fence", "window", "wall", "ball", "book", "bag",
         "basket", "jacket", "mirror", "clock", "phone", "piano", "guitar", "kitchen table", "picnic table", "rain", "snow", "cloud", "smoke", "sand", "coffee", "tea", "wine", "bread", "soup", "cheese", "farmer",
         "teacher", "soldier", "king", "queen", "doctor", "fish", "elephant", "monkey", "spider", "butterfly", "marker", "pen", "brush", "scissors", "knife", "rope", "chain"]
# After "select" or "find", these are words to look for, too. By themselves they could be commands.
EDITOR_NOUNS = ["table", "column", "row", "list", "title", "heading", "header", "link", "size", "font", "color", "style", "bullet", "number", "check", "copy", "space", "center", "chapter", "page", "note", "caption"]
AFTER = ["in the corner", "by the door", "on the wall", "of my brother", "from Paris", "with a hole in it", "at the station", "under the bed", "of the king", "with green eyes", "in the rain", "next to the house"]
FONTS = ["Georgia", "Helvetica", "Times New Roman", "Arial", "Verdana", "Courier", "Palatino"]
COLORS = ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "brown", "gray", "black", "white"]
HIGHLIGHTS = ["yellow", "green", "blue", "pink", "orange", "purple", "red", "gray"]
PEOPLE = ["my sister", "the doctor", "our neighbor", "my boss", "Sam", "the kids", "my dad", "the teacher", "Alex", "the mechanic"]
LEAD = [""] * 7 + ["um ", "okay ", "please ", "can you ", "could you ", "now ", "uh ", "I'd like you to ", "let's ", "so "]
TAIL = [""] * 9 + [" please", " for me", " now", " thanks"]


def description(with_editor_words=True):
    """Something that has no meaning for an editor, although its words may: "bold young man", "small table"."""
    noun = rng.choice(EDITOR_NOUNS if with_editor_words and rng.random() < 0.3 else NOUNS)
    words = " ".join([*rng.sample(LOOKS, rng.choice([1, 1, 1, 2])), noun])
    return words + (" " + rng.choice(AFTER) if rng.random() < 0.15 else "")


def thing():
    return description() if rng.random() < 0.35 else rng.choice(THINGS)


def one_of(kinds):
    """Returns words for some text, and its code in the test phrase format."""
    kind = rng.choice(kinds)
    if kind == "selection":
        return rng.choice(SELECTED), ""
    if kind == "document":
        return rng.choice(WHOLE), "document"
    if kind == "named":
        words = rng.choice(PARTS) if rng.random() < 0.4 else rng.choice(NAMED).format(x=thing())
        return words, "named"
    if kind == "line":  # Understood, so that tbird can say that lines do not work yet.
        position = rng.choice(["current", *LINES])
        return rng.choice(LINES[position]), f"line {position}".strip()
    unit = rng.choice(UNITS)
    if kind == "amount":
        return rng.choice([("a " + unit, unit), ("one " + unit, unit), (f"{rng.choice(NUMBERS)} {unit}s", unit)])
    if kind == "bare":
        return "the " + unit, unit
    position = rng.choice([*POSITIONS, "last"])
    if rng.random() < 0.25:
        position = rng.choice(list(MANY))
        words = rng.choice(MANY[position]).format(n=rng.choice(NUMBERS), u=unit)
    else:
        words = rng.choice(POSITIONS[position]).format(u=unit)
    code = f"{unit} {position}".strip()
    if position in ("first", "last") and rng.random() < 0.35:
        container = rng.choice(LARGER[unit])
        words += f" {rng.choice(['of', 'in'])} {rng.choice(['the', 'this'])} {container}"
        code += f" of {container}"
    return words, code


SLOTS = {
    "{t}": ["selection"] * 5 + ["position"] * 7 + ["bare", "document"],
    "{s}": ["selection"] * 6 + ["paragraph"],
    "{p}": ["position"] * 9 + ["document"],
    "{u}": ["amount"],
    "{w}": ["bare"] * 3 + ["position", "whole"],
}


def fill(command, wording, unsupported=False, code=""):
    """Makes one phrase and its code from a wording. `unsupported` picks a target that commands cannot find yet.
    `code` is the target of wordings that name it themselves."""
    if "@" in wording:
        wording, code = (part.strip() for part in wording.split("@"))
    for slot, kinds in SLOTS.items():
        if slot not in wording:
            continue
        kind = rng.choice(kinds)
        if kind == "paragraph":  # Paragraph commands act on the paragraph with the cursor.
            words, code = rng.choice(["this paragraph", "the current paragraph"]), "paragraph current"
        elif kind == "whole":
            words, code = rng.choice(["the document", "the whole document"]), "document"
        else:
            words, code = one_of([kind])
        if slot == "{t}" and unsupported:
            words, code = one_of(["named", "named", "named", "line"])
        if slot == "{p}" and command == "navigate.unit" and code == "document":
            words, code = one_of(["position"])
        wording = wording.replace(slot, words)
    while "{x}" in wording:
        wording = wording.replace("{x}", thing(), 1)
    while "{d}" in wording:
        wording = wording.replace("{d}", description(), 1)
    wording = wording.replace("{hc}", rng.choice(HIGHLIGHTS)).replace("{n}", rng.choice(NUMBERS)).replace("{f}", rng.choice(FONTS))
    return wording, command + (f" | {code}" if code else "")


def normal(text):
    return re.sub(r"[^a-z0-9 ]", "", text.lower()).strip()


held_out = {normal(line.split(" => ")[0]) for path in TESTS.glob("*.txt") for line in path.read_text().splitlines() if " => " in line}
phrases = {}


def add(phrase, code, dress=True):
    if dress:
        phrase = rng.choice(LEAD) + phrase + rng.choice(TAIL)
        if rng.random() < 0.3:
            phrase = phrase[0].upper() + phrase[1:] + "."
    if normal(phrase) not in held_out:
        phrases.setdefault(phrase, code)


commands = {entry["path"]: entry for entry in json.loads(Path(sys.argv[1]).read_text())}

# The targets of these commands are part of their wordings, or they take free text, so the
# paraphrases have to cover them.
BY_HAND = ("navigate.", "select.", "change.replace.", "change.font.named", "change.size.points", "change.line-spacing.exact")
for path, entry in commands.items():
    if path.startswith(BY_HAND):
        continue
    for wording in rng.sample(entry["phrases"], min(FROM_TREE, len(entry["phrases"]))):
        words = wording.replace("…", rng.choice(["the", "this", "that", ""])).lower()
        if path.startswith("change.highlight.") and path != "change.highlight.none":
            words = f"highlight {rng.choice(['it', 'this', 'that'])} in {words}"
        add(re.sub(r"\s+", " ", words).strip(), path)

missing = set(commands)
for line in (HERE / "phrases/paraphrases.txt").read_text().splitlines():
    if not line or line.startswith("#"):
        continue
    command, wordings = line.split(" => ")
    command, _, target = command.partition(" | ")
    colors = COLORS if command.endswith(".COLOR") else HIGHLIGHTS if command.endswith(".HIGHLIGHT") else [None]
    for color in colors:
        path = command if color is None else command.rsplit(".", 1)[0] + "." + color
        assert path in commands, f"{path} is not in the command tree"
        missing.discard(path)
        options = [w.strip() for w in wordings.split(" | ")]
        for wording in options if color is None else rng.sample(options, 5):
            for _ in range(PER_WORDING if color is None and "{" in wording else 1):
                phrase, code = fill(path, wording.replace("{c}", color or ""), code=target)
                add(phrase, code)
            # Acting on the wrong text is the worst mistake, and deleting it most of all.
            for _ in range((4 if path == "change.delete" else 1) if "{t}" in wording else 0):
                add(*fill(path, wording.replace("{c}", color or ""), unsupported=True))
if missing:
    print("No paraphrases yet for:", ", ".join(sorted(missing)))

for line in (HERE / "phrases/other.txt").read_text().splitlines():
    if "{t}" in line and not line.startswith("#"):
        # Requests for what tbird does not have. They come in as many forms as commands do.
        for _ in range(PER_WORDING):
            add(fill("none", line)[0], "none")
    elif line and not line.startswith("#"):
        for person in rng.sample(PEOPLE, 2) if "{p}" in line else [""]:
            add(line.replace("{p}", person), "none", dress=False)
            add(line.replace("{p}", person).capitalize() + ".", "none", dress=False)

for _ in range(BARE):
    words = description(with_editor_words=False)
    add(rng.choice(["", "", "the ", "a ", "my ", "that "]) + words, "none", dress=False)

for path in sorted((HERE / "phrases").glob("real*.txt")):
    for line in path.read_text().splitlines():
        if " => " in line and not line.startswith("#"):
            add(*line.split(" => "), dress=False)

lines = [f"{phrase} => {code}" for phrase, code in phrases.items()]
rng.shuffle(lines)
Path(sys.argv[2]).write_text("\n".join(lines) + "\n")
print(len(lines), "training phrases")
