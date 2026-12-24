"""Fine-tunes Laya on answered questions, which `voice-model questions` makes.

    python train.py questions.jsonl <base checkpoint> <output folder> [--epochs 5]

Only the top encoder layers and the decision head are trained. That keeps memory low enough for a 16 GB Mac.
"""
import argparse
import json
import random
import tempfile
import time

import laya.train as laya_train

from settings import LENGTHS, NO_MATCH, NO_MATCH_MEANING, QUESTION_LIMIT


def rows(path):
    """The questions as the `laya` package wants them, each asked about the same text only once."""
    seen = set()
    for line in open(path):
        item = json.loads(line)
        question, text = item["question"], item["text"]
        if (question["id"], text) in seen:
            continue
        seen.add((question["id"], text))
        choices = {choice["id"]: choice["meaning"] for choice in question["choices"]}
        assert NO_MATCH not in choices
        choices[NO_MATCH] = NO_MATCH_MEANING
        yield {
            "state": {"voice_command": text}, "expected": {question["id"]: item.get("answer") or NO_MATCH},
            "questions": {question["id"]: {"type": "choice", "instructions": question["prompt"], "criteria": choices}},
        }


def balanced(data, at_least):
    """Repeats the examples of rarely asked questions. Otherwise the model hardly learns them."""
    groups = {}
    for row in data:
        groups.setdefault(next(iter(row["questions"])), []).append(row)
    # At most 6 times, so that a handful of phrases is not learned by heart.
    return [row for group in groups.values() for row in group * max(1, min(6, round(at_least / len(group))))]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("questions")
    parser.add_argument("base")
    parser.add_argument("output")
    parser.add_argument("--epochs", type=int, default=5)
    parser.add_argument("--at-least", type=int, default=300, help="repeat rare questions until there are about this many examples")
    parser.add_argument("--layers", type=int, default=8, help="how many top encoder layers to train")
    parser.add_argument("--limit", type=int, help="use only this many questions, to try things out")
    args = parser.parse_args()

    load_checkpoint = laya_train.load_checkpoint

    def load_partly_frozen(path):
        model, tokenizer, config = load_checkpoint(path)
        model.encoder.requires_grad_(False)
        for part in [*model.encoder.layers[-args.layers:], model.encoder.final_norm]:
            part.requires_grad_(True)
        return model, tokenizer, config

    laya_train.load_checkpoint = load_partly_frozen
    data = balanced(list(rows(args.questions)), args.at_least)
    random.Random(7).shuffle(data)
    data = data[:args.limit]
    print(f"{len(data)} questions", flush=True)
    start = time.time()
    with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as file:
        file.writelines(json.dumps(row) + "\n" for row in data)
        file.flush()
        laya_train.finetune(file.name, args.base, args.output, laya_train.TrainConfig(
            epochs=args.epochs, micro_batch=8, grad_accum=2, encoder_lr=5e-5, head_lr=2e-4, loss="soft-ce", shuffle_options=("choice",),
            max_len=LENGTHS[-1], head_max_len=QUESTION_LIMIT, log_every=20))
    print(f"took {(time.time() - start) / 60:.1f} minutes")


if __name__ == "__main__":
    main()
