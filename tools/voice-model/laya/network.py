"""Laya's network, written plainly so that Core ML can convert it.

It is ModernBERT-large with a small decision head, and gives the same numbers as the `laya` package.
It takes one question at a time: token ids, and which tokens stand for the choices.
"""
import json
from pathlib import Path

import torch
from safetensors.torch import load_file
from torch import nn
from torch.nn import functional as F

WIDTH, HEADS, HEAD_WIDTH = 1024, 16, 64
PADDING = 50283


def attention(q, k, v, mask):
    scores = q @ k.transpose(-1, -2) * HEAD_WIDTH**-0.5
    return (scores + mask).softmax(-1) @ v


def split_heads(x):
    return x.reshape(1, -1, HEADS, HEAD_WIDTH).transpose(1, 2)


def join_heads(x):
    return x.transpose(1, 2).reshape(1, -1, WIDTH)


def rotate(x, cos, sin):
    a, b = x.split(HEAD_WIDTH // 2, dim=-1)
    return x * cos + torch.cat((-b, a), dim=-1) * sin


class Norm(nn.LayerNorm):
    def __init__(self):
        super().__init__(WIDTH, eps=1e-5, bias=False)


class EncoderLayer(nn.Module):
    def __init__(self, index):
        super().__init__()
        self.is_global = index % 3 == 0
        self.attn_norm = Norm() if index else nn.Identity()
        self.attn = nn.ModuleDict({"Wqkv": nn.Linear(WIDTH, 3 * WIDTH, bias=False), "Wo": nn.Linear(WIDTH, WIDTH, bias=False)})
        self.mlp_norm = Norm()
        self.mlp = nn.ModuleDict({"Wi": nn.Linear(WIDTH, 5248, bias=False), "Wo": nn.Linear(2624, WIDTH, bias=False)})

    def forward(self, x, mask, cos, sin):
        q, k, v = (split_heads(part) for part in self.attn["Wqkv"](self.attn_norm(x)).split(WIDTH, dim=-1))
        x = x + self.attn["Wo"](join_heads(attention(rotate(q, cos, sin), rotate(k, cos, sin), v, mask)))
        a, gate = self.mlp["Wi"](self.mlp_norm(x)).split(2624, dim=-1)
        return x + self.mlp["Wo"](F.gelu(a) * gate)


class HeadLayer(nn.Module):
    def __init__(self):
        super().__init__()
        self.norm1, self.norm2 = nn.LayerNorm(WIDTH), nn.LayerNorm(WIDTH)
        self.qkv, self.out = nn.Linear(WIDTH, 3 * WIDTH), nn.Linear(WIDTH, WIDTH)
        self.linear1, self.linear2 = nn.Linear(WIDTH, 4 * WIDTH), nn.Linear(4 * WIDTH, WIDTH)

    def forward(self, x, mask):
        q, k, v = (split_heads(part) for part in self.qkv(self.norm1(x)).split(WIDTH, dim=-1))
        x = x + self.out(join_heads(attention(q, k, v, mask)))
        return x + self.linear2(F.relu(self.linear1(self.norm2(x))))


class Laya(nn.Module):
    """Returns a score for every token. Only the scores of the `[MASK]` tokens before the choices count."""

    def __init__(self, longest=512):
        super().__init__()
        self.embeddings = nn.Embedding(50368, WIDTH)
        self.embeddings_norm = Norm()
        self.layers = nn.ModuleList(EncoderLayer(i) for i in range(28))
        self.final_norm = Norm()
        self.type_emb = nn.Embedding(3, WIDTH)
        self.head = nn.ModuleList(HeadLayer() for _ in range(2))
        self.scorer = nn.Sequential(nn.LayerNorm(WIDTH), nn.Linear(WIDTH, WIDTH), nn.GELU(), nn.Linear(WIDTH, 1))
        positions = torch.arange(longest).float()
        for name, theta in (("global", 160000.0), ("local", 10000.0)):
            angles = positions[:, None] / theta ** (torch.arange(0, HEAD_WIDTH, 2).float() / HEAD_WIDTH)
            angles = torch.cat((angles, angles), dim=-1)
            self.register_buffer(f"{name}_cos", angles.cos(), persistent=False)
            self.register_buffer(f"{name}_sin", angles.sin(), persistent=False)
        far = (positions[:, None] - positions[None]).abs() > 64
        self.register_buffer("window", far.float() * -1e4, persistent=False)

    def forward(self, tokens):
        n = tokens.shape[1]
        padding = (tokens == PADDING).float()[:, None, None, :] * -1e4
        masks = {True: padding, False: torch.minimum(padding, self.window[:n, :n])}
        turns = {True: (self.global_cos[:n], self.global_sin[:n]), False: (self.local_cos[:n], self.local_sin[:n])}
        x = self.embeddings_norm(self.embeddings(tokens))
        for layer in self.layers:
            x = layer(x, masks[layer.is_global], *turns[layer.is_global])
        x = self.final_norm(x) + self.type_emb.weight[QUESTION_TYPE]
        for layer in self.head:
            x = layer(x, padding)
        return self.scorer(x).squeeze(-1)


# Laya's "choice" questions. It also knows "score" and "noul" ones, which tbird does not use.
QUESTION_TYPE = 0


def load(folder):
    """Reads a checkpoint of the `laya` package."""
    renames = {"encoder.embeddings.tok_embeddings.": "embeddings.", "encoder.embeddings.norm.": "embeddings_norm.",
               "encoder.": "", "self_attn.in_proj_": "qkv.", "self_attn.out_proj.": "out."}
    weights = {}
    for name, value in load_file(Path(folder) / "model.safetensors").items():
        if name.startswith("act_head") or name == "temperature":
            continue
        name = name.replace("head.layers.", "head.")
        for old, new in renames.items():
            name = name.replace(old, new)
        weights[name] = value.float()
    model = Laya()
    model.load_state_dict(weights, strict=True)
    return model.eval()


def temperature(folder):
    return json.loads((Path(folder) / "rl_agent_config.json").read_text())["temperature"][QUESTION_TYPE]
