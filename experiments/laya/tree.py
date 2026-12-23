"""The example command tree. Each question picks one branch; `questions_for` says what to ask next.

Commands are written as short strings, such as "select sentence previous" or
"format bold word previous x2".
"""

ACTION = {
    "type": "choice",
    "instructions": "What does the user want the text editor to do?",
    "criteria": {
        "select": "select or highlight text",
        "delete": "delete, erase, or remove text",
        "format": "change how text looks, such as bold, italic, heading, or list",
        "move": "move the cursor to another place",
        "undo": "undo or take back the last change",
        "redo": "redo or bring back a change that was undone",
        "other": "something else that is not an editing command",
    },
}

UNITS = {
    "word": "a word or several words",
    "sentence": "a sentence or several sentences",
    "paragraph": "a paragraph or several paragraphs",
    "document": "the whole document, all the text, everything",
}

TARGET = {
    "type": "choice",
    "instructions": "Which piece of text does the user mean?",
    "criteria": {
        "selection": "this, that, or it: the text that is already selected",
        **UNITS,
    },
}

SELECT_TARGET = {
    "type": "choice",
    "instructions": "Which piece of text does the user want to select?",
    "criteria": UNITS,
}

POSITION = {
    "type": "choice",
    "instructions": "Which one does the user mean, relative to the cursor?",
    "criteria": {
        "previous": "the last or previous one, just before the cursor",
        "current": "this one, the current one, where the cursor is",
        "next": "the next or following one, after the cursor",
        "first": "the first one in the document",
    },
}

STYLE = {
    "type": "choice",
    "instructions": "Which formatting does the user want?",
    "criteria": {
        "bold": "bold, heavier, or thicker text",
        "italic": "italic or slanted text",
        "underline": "underlined text, a line under it",
        "heading": "a heading or title",
        "list": "a bulleted list or bullet points",
        "plain": "plain, normal text with formatting removed",
    },
}

WHERE = {
    "type": "choice",
    "instructions": "Where does the user want the cursor to go?",
    "criteria": {
        "previous": "back or left, to the previous one",
        "next": "forward or right, to the next one",
        "start": "to the start, beginning, or top",
        "end": "to the end or bottom",
    },
}

MOVE_UNIT = {
    "type": "choice",
    "instructions": "What does the user want to move by or within?",
    "criteria": UNITS,
}

# The slots each action needs, in the order they are written in a command.
SLOTS = {
    "select": {"target": SELECT_TARGET, "position": POSITION},
    "delete": {"target": TARGET, "position": POSITION},
    "format": {"style": STYLE, "target": TARGET, "position": POSITION},
    "move": {"where": WHERE, "unit": MOVE_UNIT},
    "undo": {},
    "redo": {},
    "other": {},
}


def prune(action, slots):
    """Drops slots that mean nothing for this command, such as a position for "everything"."""
    slots = dict(slots)
    if slots.get("target") in ("document", "selection"):
        slots.pop("position", None)
    return slots


def render(action, slots, count=1):
    """Writes a command as a string."""
    kept = prune(action, slots)
    parts = [action] + [kept[name] or "?" for name in SLOTS[action] if name in kept]
    if count > 1 and action in ("select", "delete", "format", "move"):
        parts.append(f"x{count}")
    return " ".join(parts)


def parse(command):
    """Reads a command string back into (action, slots, count)."""
    parts = command.split()
    count = int(parts.pop()[1:]) if parts[-1][0] == "x" and parts[-1][1:].isdigit() else 1
    action, values = parts[0], parts[1:]
    slots = dict(zip(SLOTS[action], values))
    for name, value in slots.items():
        assert value in SLOTS[action][name]["criteria"], command
    assert render(action, slots, count) == command, command
    return action, slots, count
