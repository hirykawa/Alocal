#!/bin/bash
set -eu
mkdir -p "$1/pups"
cp pups/{convert.mjs,install.mjs,quant.wasm,header.bin.gz,layout.json.gz,sha256.txt} "$1/pups/"
