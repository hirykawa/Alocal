#!/bin/bash
set -euo pipefail
mkdir -p .build
cd .build
if [ ! -d llama ]; then
  curl -fsSL https://codeload.github.com/ggml-org/llama.cpp/tar.gz/1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c -o src.tar.gz
  echo 'b529c6955021d857770c66827abf3139377442f1ac0245ba75031cfd772691e1  src.tar.gz' | shasum -a 256 -c -
  tar xzf src.tar.gz
  mv llama.cpp-1f1e6cb26a478c772d8d1c1d456f62ecd1a3be6c llama
fi
if [ ! -x bin/node ]; then
  curl -fsSL https://nodejs.org/dist/v24.24.0/node-v24.24.0-darwin-arm64.tar.gz -o node.tgz
  echo 'a729e07b7a04780eaf657544ab0a6d6c25a64a06f835cbc4caf50d9fe4126e14  node.tgz' | shasum -a 256 -c -
  tar xzf node.tgz --strip-components=1 node-v24.24.0-darwin-arm64/bin/node node-v24.24.0-darwin-arm64/LICENSE
fi
cmake -DCMAKE_C_FLAGS="-ffile-prefix-map=$PWD=." -DCMAKE_CXX_FLAGS="-ffile-prefix-map=$PWD=." -DCMAKE_OBJC_FLAGS="-ffile-prefix-map=$PWD=." -S llama -B build -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF
cmake --build build --target llama-server -j 8
