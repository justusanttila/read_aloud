"""Packs the guesser's weights for assets/english/, one file for each accent.

    curl -LO https://huggingface.co/PeterReid/graphemes_to_phonemes_en_us/resolve/a5631b285d18d59483c32c0c3379cb9fac924f4b/model.safetensors
    python3 tool/pack_guesser.py model.safetensors us_guesser

    curl -LO https://huggingface.co/PeterReid/graphemes_to_phonemes_en_gb/resolve/d8357d5067fa26a5c34134d6bbcf4bbf000c0ac8/model.safetensors
    python3 tool/pack_guesser.py model.safetensors gb_guesser

Every weight becomes a half precision number, one array after the other in
the order lib/src/english/word_guesser.dart reads them.
"""

import gzip
import json
import struct
import sys

import numpy as np

ATTENTION = [f"{part}_proj.{kind}" for part in ("q", "k", "v", "out") for kind in ("weight", "bias")]
FEED = ["fc1.weight", "fc1.bias", "fc2.weight", "fc2.bias"]
NORM = ["weight", "bias"]

ORDER = ["model.shared.weight"]
for side in ("encoder", "decoder"):
    layer = f"model.{side}.layers.0"
    ORDER += [f"model.{side}.embed_positions.weight"]
    ORDER += [f"model.{side}.layernorm_embedding.{n}" for n in NORM]
    ORDER += [f"{layer}.self_attn.{n}" for n in ATTENTION]
    ORDER += [f"{layer}.self_attn_layer_norm.{n}" for n in NORM]
    if side == "decoder":
        ORDER += [f"{layer}.encoder_attn.{n}" for n in ATTENTION]
        ORDER += [f"{layer}.encoder_attn_layer_norm.{n}" for n in NORM]
    ORDER += [f"{layer}.{n}" for n in FEED]
    ORDER += [f"{layer}.final_layer_norm.{n}" for n in NORM]

data = open(sys.argv[1], "rb").read()
size = struct.unpack("<Q", data[:8])[0]
header = json.loads(data[8 : 8 + size])
header.pop("__metadata__", None)


def read(name):
    start, end = header[name]["data_offsets"]
    return np.frombuffer(data[8 + size + start : 8 + size + end], "<f4")


# The one array left out does nothing.
assert set(header) - set(ORDER) == {"final_logits_bias"}
assert not read("final_logits_bias").any()

packed = b"".join(read(name).astype("<f2").tobytes() for name in ORDER)
with open(f"assets/english/{sys.argv[2]}.bin.gz", "wb") as file:
    gzip.GzipFile("", "wb", 9, file, mtime=0).write(packed)
print(len(packed), "bytes before compression")
