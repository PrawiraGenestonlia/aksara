"""Rebuild the bundled, row-quantized MiniLM model from verified safetensors."""
import array
import hashlib
import json
from pathlib import Path
import shutil
import struct
import sys

root = Path(__file__).resolve().parent.parent
source = root / ".artifacts/text-model"
dest = root / "Apps/Language"
dest.mkdir(exist_ok=True)
model = (source / "model.safetensors").read_bytes()
vocab = (source / "vocab.txt").read_bytes()
assert sys.byteorder == "little"
assert hashlib.sha256(model).hexdigest() == "53aa51172d142c89d9012cce15ae4d6cc0ca6895895114379cacb4fab128d9db"
assert hashlib.sha256(vocab).hexdigest() == "07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3"
end = struct.unpack("<Q", model[:8])[0] + 8
meta = json.loads(model[8:end])
output = bytearray(b"AKSMINI1")

def emit(key, rows, cols=1):
    item = meta[key]
    assert item["dtype"] == "F32"
    assert item["shape"] == ([rows, cols] if cols > 1 else [rows])
    a, b = item["data_offsets"]
    raw = model[end+a:end+b]
    if cols == 1:
        output.extend(raw)
        return
    weights = array.array("f", raw)
    for start in range(0,len(weights),cols):
        row = weights[start:start+cols]
        scale = max(abs(min(row)), abs(max(row)), 1e-12) / 127
        output.extend(struct.pack("<f", scale))
        output.extend(array.array("b", (round(x / scale) for x in row)).tobytes())

def norm(prefix):
    for key in ("weight","bias"):
        emit(prefix + ".LayerNorm." + key,384)

norm("embeddings")
emit("embeddings.token_type_embeddings.weight",2,384)
emit("embeddings.position_embeddings.weight",512,384)
emit("embeddings.word_embeddings.weight",30522,384)
for i in range(6):
    prefix = f"encoder.layer.{i}."
    for key, rows, cols in [("attention.self.query",384,384),("attention.self.key",384,384),
                            ("attention.self.value",384,384),("attention.output.dense",384,384),
                            ("intermediate.dense",1536,384),("output.dense",384,1536)]:
        emit(prefix + key + ".weight",rows,cols)
        emit(prefix + key + ".bias",rows)
    norm(prefix + "attention.output")
    norm(prefix + "output")
(dest / "MiniLM.q8").write_bytes(output)
(dest / "vocab.txt").write_bytes(vocab)
shutil.copyfile(source / "LICENSE.txt",dest / "LICENSE.txt")
print(len(output),hashlib.sha256(output).hexdigest())
