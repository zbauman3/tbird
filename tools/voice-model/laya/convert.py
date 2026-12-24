"""Turns a trained checkpoint into a model folder that the app can load.

    python convert.py <checkpoint folder> <output.layamodel> [--bits 16]

The folder holds the Core ML network, the tokenizer, and the settings that `LayaModel.swift` reads.
"""
import argparse
import json
import shutil
import subprocess
import tempfile
import warnings
from pathlib import Path

import numpy as np
import torch

warnings.simplefilter("ignore")
import coremltools as ct  # noqa: E402
import coremltools.optimize.coreml as cto  # noqa: E402

import network  # noqa: E402
import settings  # noqa: E402


def convert(folder, bits):
    model = network.load(folder)
    example = torch.full((1, settings.LENGTHS[0]), network.PADDING, dtype=torch.long)
    example[0, :8] = torch.arange(100, 108)
    traced = torch.jit.trace(model, example, check_trace=False)
    # Fixed lengths let Core ML plan ahead.
    shapes = [[1, n] for n in settings.LENGTHS]
    shapes = ct.EnumeratedShapes(shapes, default=shapes[0]) if len(shapes) > 1 else ct.Shape(shapes[0])
    result = ct.convert(
        traced, inputs=[ct.TensorType("tokens", shapes, dtype=np.int32)], outputs=[ct.TensorType("scores", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS15, compute_precision=ct.precision.FLOAT16,
    )
    if bits == 8:
        result = cto.linear_quantize_weights(result, cto.OptimizationConfig(cto.OpLinearQuantizerConfig(mode="linear_symmetric")))
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("output", type=Path)
    # 8 bits halve the size, but took 1.5 times as long to answer on an M1 Pro, and are less exact.
    parser.add_argument("--bits", type=int, choices=[8, 16], default=16)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        package = Path(temporary) / "network.mlpackage"
        convert(args.checkpoint, args.bits).save(str(package))
        subprocess.run(["xcrun", "coremlcompiler", "compile", package, temporary], check=True, stdout=subprocess.DEVNULL)
        if args.output.exists():
            shutil.rmtree(args.output)
        args.output.mkdir(parents=True)
        shutil.move(Path(temporary) / "network.mlmodelc", args.output / "network.mlmodelc")
    shutil.copy(args.checkpoint / "tokenizer/tokenizer.json", args.output)
    (args.output / "settings.json").write_text(json.dumps({
        "format": settings.FORMAT,
        "name": args.output.stem,
        "temperature": network.temperature(args.checkpoint),
        "askBelow": settings.ASK_BELOW,
        "noMatch": f"{settings.NO_MATCH}: {settings.NO_MATCH_MEANING}",
        "lengths": settings.LENGTHS,
        "questionLimit": settings.QUESTION_LIMIT,
    }, indent=2) + "\n")


if __name__ == "__main__":
    main()
