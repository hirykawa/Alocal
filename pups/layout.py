"""Build-time only. Derive the GGUF layout from pinned llama.cpp and Pack of Pups metadata."""

import json
import sys
from pathlib import Path

import torch
from safetensors import safe_open

sys.path[:0] = [".build/llama", ".build/llama/gguf-py"]
import gguf
from conversion.base import LazyTorchTensor as Lazy
from conversion.qwen4exp import Qwen4ExpTextModel

root = Path(".build/pups")
meta = json.loads((root / "pack.json").read_text())
small = safe_open(root / "small.safetensors", framework="pt")
config = json.loads((root / "config.json").read_text())
config["architectures"] = ["Qwen4ExpForConditionalGeneration"]


class Layout(Qwen4ExpTextModel):
    model_arch = gguf.MODEL_ARCH.QWEN4EXP
    no_mtp = True
    _SHARED_INPUT_MERGES = ()

    def index_local_tensors(self, prefix):
        out = {}
        for key in meta["weight_map"]:
            name = key.replace("model.language_model.", "model.")
            if key in small.keys():
                v = small.get_tensor(key)
                shape = v.shape
                dtype = v.dtype
            else:
                shape = meta["expert_shapes"].get(
                    key, meta["shapes"].get(key, meta["lookup_shape"])
                )
                dtype = torch.float32

            def load(k=key, shape=tuple(shape), dt=dtype):
                return Lazy(
                    meta=Lazy.meta_with_dtype_and_shape(dt, shape),
                    args=(k,),
                    func=lambda n: small.get_tensor(n),
                )

            out[name] = load
        return out

    def tensor_force_quant(self, name, new_name, bid, n_dims):
        if ".experts." in name or ".ngram_embedding.shard_" in name:
            return gguf.GGMLQuantizationType.Q4_0
        return super().tensor_force_quant(name, new_name, bid, n_dims)

    def modify_tensors(self, tensor, name, bid):
        for dst, t in super().modify_tensors(tensor, name, bid):
            plan[dst] = name.replace("model.", "model.language_model.", 1)
            yield dst, t


plan = {}
model = Layout(
    root,
    gguf.LlamaFileType.MOSTLY_Q8_0,
    Path(".build/header.bin"),
    hparams=config,
    model_name="Loyal Pack of Pups",
)
model.prepare_tensors()
model.prepare_metadata(vocab_only=False)
w = model.gguf_writer
w.write_header_to_file(path=model.fname_out)
w.write_kv_data_to_file()
w.write_ti_data_to_file()
f = w.fout[0]
w.write_padding(f, f.tell())
pos = f.tell()
layout = []
for name, t in w.tensors[0].items():
    layout.append([name, plan[name], pos, t.nbytes, t.dtype.name])
    pos += gguf.GGUFWriter.ggml_pad(t.nbytes, 32)
w.close()
Path(".build/layout.json").write_text(json.dumps(layout, indent=1))
print(len(layout), pos)
