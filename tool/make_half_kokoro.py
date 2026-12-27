"""Makes assets/kokoro/model_fp16_graph.onnx.gz.

    base=https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/1939ad2a8e416c0acfeecc08a694d14ef25f2231/onnx
    curl -LO $base/model.onnx
    curl -LO $base/model_fp16.onnx
    python3 tool/make_half_kokoro.py model.onnx model_fp16.onnx

The published model_fp16.onnx also calculates in half precision, which gives
silence for about one sentence in twelve. This takes the calculation of the
full model and has it read its large weights out of model_fp16.onnx, widening
each one as it is loaded. The weights are found by their place in that file,
so the two belong together: a new model_fp16.onnx needs a new graph.
"""

import gzip
import hashlib
import sys

import numpy as np
import onnx
from onnx import TensorProto, helper

full = onnx.load(sys.argv[1])
raw = open(sys.argv[2], "rb").read()
halves = {t.name: t for t in onnx.load(sys.argv[2]).graph.initializer}

widen = []
for weight in full.graph.initializer:
    if weight.data_type != TensorProto.FLOAT or np.prod(weight.dims) <= 1000:
        continue
    half = halves[weight.name]
    assert half.data_type == TensorProto.FLOAT16 and half.dims == weight.dims
    name = weight.name
    where = {
        "location": "model_fp16.onnx",
        "offset": raw.index(half.raw_data),
        "length": len(half.raw_data),
    }
    weight.Clear()
    weight.name = f"{name}_half"
    weight.dims.extend(half.dims)
    weight.data_type = TensorProto.FLOAT16
    weight.data_location = TensorProto.EXTERNAL
    for key, value in where.items():
        weight.external_data.add(key=key, value=str(value))
    widen.append(
        helper.make_node("Cast", [weight.name], [name], f"widen_{name}", to=TensorProto.FLOAT)
    )

nodes = list(full.graph.node)
del full.graph.node[:]
full.graph.node.extend(widen + nodes)
graph = full.SerializeToString(deterministic=True)
with open("assets/kokoro/model_fp16_graph.onnx.gz", "wb") as file:
    gzip.GzipFile("", "wb", 9, file, mtime=0).write(graph)
print(len(graph), hashlib.sha256(graph).hexdigest())
