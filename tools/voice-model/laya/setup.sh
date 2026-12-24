#!/bin/sh
# Gets everything that training Laya needs, about 3 GB, into tools/voice-model/work. Safe to run again.
set -e
cd "$(dirname "$0")/.."
mkdir -p work
export UV_PYTHON_INSTALL_DIR="$PWD/work/python" UV_CACHE_DIR="$PWD/work/cache"
[ -x work/uv/bin/uv ] || { python3 -m venv work/uv && work/uv/bin/pip install --quiet uv; }
# Two environments, because Core ML Tools needs an older PyTorch.
for part in train convert; do
    [ -d "work/$part" ] || work/uv/bin/uv venv --quiet --python 3.13 "work/$part"
    work/uv/bin/uv pip install --quiet --python "work/$part/bin/python" -r "laya/requirements-$part.txt"
done
rm -rf work/cache
[ -f work/base/model.safetensors ] || work/train/bin/hf download convaiinnovations/laya \
    --revision ed6524f5ce8961e6b8dbd25004fa9b8ac8e80ec5 --local-dir work/base \
    config.json rl_agent_config.json model.safetensors encoder/config.json tokenizer/tokenizer.json tokenizer/tokenizer_config.json
echo "Ready. Next: tools/voice-model/build.sh"
