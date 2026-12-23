"""Type a command and see how Laya classifies it.

    .venv/bin/python try.py                     # pick the best model that is available
    .venv/bin/python try.py --model models/base
"""
import argparse
import os

import keywords
from engine import LayaEngine
from tree import render

parser = argparse.ArgumentParser()
parser.add_argument("--model", default="models/tuned" if os.path.exists("models/tuned/model.safetensors") else "models/base")
parser.add_argument("--threshold", type=float, default=0.6, help="below this confidence, the app would ask")
args = parser.parse_args()

print(f"Loading {args.model}...")
engine = LayaEngine(args.model)
print('Type a command, such as "select the last sentence, then delete it". Press Ctrl-D to quit.')
while True:
    try:
        speech = input("\n> ").strip()
    except (EOFError, KeyboardInterrupt):
        print()
        break
    for result in engine.run(speech):
        verdict = "run" if result.confidence >= args.threshold else "not sure, would ask"
        print(f'\n  "{result.text}"')
        print(f"  => {result.command}   [{verdict}, {result.confidence:.0%} sure, {result.ms:.0f} ms]")
        for name, choice, p, other, other_p in result.steps:
            print(f"     {name:<9} {choice:<10} {p:>4.0%}   (next: {other} {other_p:.0%})")
        print(f"     keywords alone: {render(*keywords.classify(result.text))}")
