"""Scores each question in the tree separately, always following the correct branch.

    .venv/bin/python steps.py
"""
import collections

from engine import LayaEngine
from evaluate import load
from tree import ACTION, SLOTS, parse

FILES = ("test", "fresh", "final")

engine = LayaEngine("models/tuned")
right, total = collections.Counter(), collections.Counter()
for name in FILES:
    for phrase, expected in load(f"phrases/{name}.txt"):
        action, slots, _ = parse(expected)
        questions = {"action": ACTION, **{slot: SLOTS[action][slot] for slot in slots}}
        got = engine._ask(phrase, questions, [])
        for question, want in {"action": action, **slots}.items():
            for key in (question, f"{question} ({name})"):
                total[key] += 1
                right[key] += got[question] == want
for key in total:
    print(f"{key:<20} {right[key]}/{total[key]} ({right[key] / total[key]:.0%})")
