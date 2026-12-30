"""Inspect the pinned ONNX protobuf without loading or executing a model."""
from collections import Counter
from hashlib import sha256
from io import BytesIO
import requests

URL = ("https://huggingface.co/Xenova/whisper-tiny/resolve/"
       "5332fcc35e32a33b86612b9a57a89be7906102b1/onnx/encoder_model_quantized.onnx")
DIGEST = "fd9d995b9dcb0520f0dbf6cf68651af639fc385f594d9d876e69ca2802dc438e"


def varint(stream):
    value = 0
    for shift in range(0, 70, 7):
        byte = stream.read(1)[0]
        value |= (byte & 127) << shift
        if byte < 128:
            return value
    raise ValueError("invalid protobuf integer")


def values(raw, field):
    stream = BytesIO(raw)
    while stream.tell() < len(raw):
        key = varint(stream)
        wire = key & 7
        if wire == 0:
            value = varint(stream)
        else:
            size = varint(stream) if wire == 2 else {1: 8, 5: 4}[wire]
            value = stream.read(size)
        if key >> 3 == field:
            yield value


def first(data, key, default=b""):
    return next(values(data, key), default)


if __name__ == "__main__":
    with requests.get(URL, stream=True, timeout=35) as response:
        response.raise_for_status()
        raw = response.raw.read(10124911, decode_content=True)
    if len(raw) != 10124910 or sha256(raw).hexdigest() != DIGEST:
        raise ValueError("unexpected artifact")
    graph = first(raw, 7)
    print("opsets", [(first(x, 1), first(x, 2)) for x in values(raw, 8)])
    print(Counter(first(node, 4).decode() for node in values(graph, 1)))
    for field in (11, 12):
        for item in values(graph, field):
            tensor = first(first(item, 2), 1)
            print(first(item, 1), first(tensor, 1),
                  [first(d, 1, first(d, 2)) for d in values(first(tensor, 2), 1)])
    types = {first(t, 8): first(t, 2) for t in values(graph, 5)}
    for node in values(graph, 1):
        if first(node, 4) == b"ConvInteger":
            weight = list(values(node, 1))[1]
            print("ConvInteger weight", weight, "ONNX type", types.get(weight))
