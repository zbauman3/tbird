"""Scores Laya and the keyword matcher on a phrase file.

    .venv/bin/python evaluate.py phrases/test.txt --model models/base
"""
import argparse
import statistics

import keywords
from engine import LayaEngine
from text import split_commands
from tree import parse, render


def load(path):
    rows = [line.strip().split(" => ") for line in open(path) if line.strip() and not line.startswith("#")]
    for _, expected in rows:
        for command in expected.split(" ; "):
            parse(command)
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phrases", nargs="?", default="phrases/test.txt")
    parser.add_argument("--model", default="models/base")
    parser.add_argument("--device")
    parser.add_argument("--quiet", action="store_true", help="hide the list of mistakes")
    args = parser.parse_args()
    rows = load(args.phrases)
    engine = LayaEngine(args.model, args.device)

    if any(" ; " in expected for _, expected in rows):
        right = 0
        for speech, expected in rows:
            got = " ; ".join(result.command for result in engine.run(speech))
            right += got == expected
            print(f"{'ok  ' if got == expected else 'MISS'} {speech!r}: {got}" + ("" if got == expected else f"   (want {expected})"))
        print(f"\n{args.phrases}: {right}/{len(rows)} chains fully right")
        return

    results = [engine.classify(phrase) for phrase, _ in rows]
    words = [render(*keywords.classify(phrase)) for phrase, _ in rows]
    wanted = [expected for _, expected in rows]
    n = len(rows)

    def score(name, got):
        action = sum(g.split()[0] == w.split()[0] for g, w in zip(got, wanted))
        full = sum(g == w for g, w in zip(got, wanted))
        print(f"{name:<22} action {action}/{n} ({action / n:.0%})   full command {full}/{n} ({full / n:.0%})")

    print(f"{args.phrases}, {n} phrases, {args.model}")
    score("keywords", words)
    score("laya", [r.command for r in results])
    # Trust keywords only when every slot matched and they found a command.
    score("keywords, then laya", [w if "?" not in w and w != "other" else r.command for w, r in zip(words, results)])
    times = sorted(r.ms for r in results)
    print(f"latency: median {statistics.median(times):.0f} ms, slowest {times[-1]:.0f} ms")
    print("if the app only runs commands above a confidence threshold:")
    for threshold in (0.0, 0.5, 0.6, 0.7, 0.8, 0.9):
        kept = [(r, w) for r, w in zip(results, wanted) if r.confidence >= threshold]
        wrong = sum(r.command != w for r, w in kept)
        print(f"  >= {threshold:.1f}: runs {len(kept)}/{n}, {wrong} of them wrong")
    if not args.quiet:
        for result, want in zip(results, wanted):
            if result.command != want:
                print(f"  MISS {result.text!r}: {result.command} ({result.confidence:.2f})   want {want}")


if __name__ == "__main__":
    main()
