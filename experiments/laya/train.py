"""Fine-tunes the top of Laya on the generated commands.

    .venv/bin/python train.py --epochs 2

Only the top encoder layers and the decision head are trained. That keeps memory low enough for a 16 GB Mac.
"""
import argparse
import time

import laya.train as laya_train

parser = argparse.ArgumentParser()
parser.add_argument("--epochs", type=int, default=2)
parser.add_argument("--layers", type=int, default=8, help="how many top encoder layers to train")
parser.add_argument("--data", default="models/train.jsonl")
parser.add_argument("--out", default="models/tuned")
args = parser.parse_args()

load_checkpoint = laya_train.load_checkpoint


def load_partly_frozen(path):
    model, tokenizer, config = load_checkpoint(path)
    model.encoder.requires_grad_(False)
    for part in [*model.encoder.layers[-args.layers:], model.encoder.final_norm]:
        part.requires_grad_(True)
    trained = sum(p.numel() for p in model.parameters() if p.requires_grad)
    print(f"training {trained / 1e6:.0f}M of {sum(p.numel() for p in model.parameters()) / 1e6:.0f}M parameters", flush=True)
    return model, tokenizer, config


laya_train.load_checkpoint = load_partly_frozen
start = time.time()
laya_train.finetune(args.data, "models/base", args.out, laya_train.TrainConfig(
    epochs=args.epochs, micro_batch=16, grad_accum=2, loss="soft-ce", shuffle_options=("choice",), log_every=20))
print(f"took {(time.time() - start) / 60:.1f} minutes")
