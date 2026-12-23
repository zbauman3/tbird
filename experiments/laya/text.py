"""Plain-code steps around the model: splitting speech into commands and reading counts."""
import re

VERBS = (
    "select highlight grab mark delete erase remove cut clear scrap drop kill lose make bold italicize "
    "underline format turn change set strip move go jump take put undo redo bring get"
).split()
_VERB = "(?:" + "|".join(VERBS) + ")"
_SPLIT = re.compile(
    r"[.;!?]+\s*|\s*,?\s*\b(?:and then|then|after that)\b,?\s*"
    rf"|\s*,\s*(?:and\s+)?(?={_VERB}\b)|\s+and\s+(?={_VERB}\b)"
    # Dictation often has no punctuation: "select this sentence make it italic".
    rf"|(?:(?<=word)|(?<=words)|(?<=sentence)|(?<=sentences)|(?<=paragraph)|(?<=paragraphs))\s+(?={_VERB}\s+(?:it|that|them)\b)",
    re.IGNORECASE,
)
_NUMBERS = {"two": 2, "couple": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10}
_COUNT = re.compile(rf"\b(\d+|{'|'.join(_NUMBERS)})\b(?:\s+of)?(?:\s+\w+)?\s+(?:words|sentences|paragraphs)\b", re.IGNORECASE)


def split_commands(text):
    """Splits "select the last sentence, then delete it" into its separate commands."""
    return [part.strip() for part in _SPLIT.split(text) if part and part.strip()]


def read_count(text):
    """Returns how many units the user asked for, or 1."""
    match = _COUNT.search(text)
    if not match:
        return 1
    raw = match.group(1).lower()
    return _NUMBERS.get(raw) or int(raw)
