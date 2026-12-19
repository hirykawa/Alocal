# Pack of Pups conversion

The application downloads only the data shards and pack metadata from
[LoyalAI/Pack-of-Pups](https://huggingface.co/LoyalAI/Pack-of-Pups/tree/0fd0bfd5114e9bb85a1423a2908c6eac22ccdc66)
on request. The original checkpoint by Loyal AI is based on Qwen4-35B-A3B.
The tokenizer, template and model metadata in the compressed GGUF header are derived
from that revision and distributed under [Apache 2.0](../licenses/Loyal.txt).
Alocal converts the text model for llama.cpp, omits MTP, uses Q4_0 for experts and
the lookup table, and uses Q8_0 and floating point for the remaining tensors.
This derived model differs from the upstream checkpoint. No generated weights are committed.

## Rebuilding the converter

The app needs neither Python nor Zig at runtime. To reproduce the mapping and WASM
from this directory's sources, work from the repository root. Run runtime.sh to
prepare the pinned llama.cpp source. Place the pinned upstream config, tokenizer,
chat template, pack.json and small.safetensors in .build/pups along with the
checkpoint's SHA256SUMS. Use Python 3.12, torch 2.11.0, transformers 5.5.0,
numpy, sentencepiece, safetensors, protobuf, tqdm, regex, requests, pyyaml and ziglang 0.14.1.

```sh
python3 pups/layout.py
gzip -nc .build/header.bin > pups/header.bin.gz
gzip -nc .build/layout.json > pups/layout.json.gz
grep -E 'pack.json|safetensors|tern$' .build/pups/SHA256SUMS > pups/sha256.txt
python3 -m ziglang cc -target wasm32-freestanding -nostdlib -O3 -msimd128 -Wl,--no-entry -Wl,--export=lookup -Wl,--export=expert -Wl,--strip-all pups/quant.c -o pups/quant.wasm
.build/bin/node --test tests/pups.test.mjs
```

The layout is specific to the pinned checkpoint. Changing a checkpoint requires
updating hashes, validating every tensor shape and transform, rebuilding the
layout and changing the cache filename. Do not use these offsets with other weights.
