"""A keyword matcher over the same tree. It is the baseline Laya has to beat."""
import re

from text import read_count
from tree import SLOTS

ACTIONS = [
    ("redo", r"\bredo\b"),
    ("undo", r"\bundo\b"),
    ("format", r"\b(bold|italics?|italicize|underlined?|heading|title|bullets?|bulleted|list|plain|formatting|unformatted)\b"),
    ("delete", r"\b(delete|erase|remove|get rid of|cut|clear)\b"),
    ("select", r"\b(select|highlight|grab|mark)\b"),
    ("move", r"\b(move|go|jump|cursor|skip)\b"),
]
WORDS = {
    "style": [("plain", r"\b(plain|clear|remove|normal|unformatted)\b"), ("bold", r"\bbold\b"), ("italic", r"\bitalic(s|ize)?\b"),
              ("underline", r"\bunderlined?\b"), ("heading", r"\b(heading|title)\b"), ("list", r"\b(bullets?|bulleted|list)\b")],
    "target": [("word", r"\bwords?\b"), ("sentence", r"\bsentences?\b"), ("paragraph", r"\bparagraphs?\b"),
               ("document", r"\b(everything|all|document|whole thing)\b"), ("selection", r"\b(this|that|it|selection)\b")],
    "position": [("previous", r"\b(last|previous)\b"), ("next", r"\b(next|following)\b"), ("first", r"\bfirst\b"),
                 ("current", r"\b(this|current|the)\b")],
    "where": [("start", r"\b(start|beginning|top)\b"), ("end", r"\b(end|bottom)\b"), ("previous", r"\b(back|left|previous|last)\b"),
              ("next", r"\b(forward|right|next|ahead)\b")],
}
WORDS["unit"] = WORDS["target"][:3] + [("document", r"\b(document|top|bottom|page|everything)\b")]


def _first(options, text):
    return next((name for name, pattern in options if re.search(pattern, text)), None)


def classify(text):
    """Returns (action, slots, count). A slot is None when no keyword matched."""
    text = text.lower()
    action = _first(ACTIONS, text) or "other"
    slots = {name: _first(WORDS[name], text) for name in SLOTS[action]}
    return action, slots, read_count(text)
