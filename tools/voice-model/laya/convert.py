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
from coremltools.models.utils import MultiFunctionDescriptor, save_multifunction  # noqa: E402

import network  # noqa: E402
import settings  # noqa: E402


def convert(model, length, bits):
    """The network for one input length. Fixed lengths let Core ML plan ahead."""
    example = torch.full((1, length), network.PADDING, dtype=torch.long)
    example[0, :8] = torch.arange(100, 108)
    traced = torch.jit.trace(model, example, check_trace=False)
    result = ct.convert(
        traced, inputs=[ct.TensorType("tokens", (1, length), dtype=np.int32)], outputs=[ct.TensorType("scores", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS15, compute_precision=ct.precision.FLOAT16,
    )
    if bits == 8:
        result = cto.linear_quantize_weights(result, cto.OptimizationConfig(cto.OpLinearQuantizerConfig(mode="linear_symmetric")))
    return result


def convert_all(folder, bits, output, temporary):
    """Saves one file with a function for each length, such as "length128". The file has the weights only once."""
    model, functions = network.load(folder), MultiFunctionDescriptor()
    for length in settings.LENGTHS:
        path = str(temporary / f"length{length}.mlpackage")
        convert(model, length, bits).save(path)
        functions.add_function(path, src_function_name="main", target_function_name=f"length{length}")
    functions.default_function_name = f"length{settings.LENGTHS[-1]}"
    save_multifunction(functions, str(output))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("output", type=Path)
    # 8 bits halve the size, but took 1.5 times as long to answer on an M1 Pro, and are less exact.
    parser.add_argument("--bits", type=int, choices=[8, 16], default=16)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        package = Path(temporary) / "network.mlpackage"
        convert_all(args.checkpoint, args.bits, package, Path(temporary))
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
