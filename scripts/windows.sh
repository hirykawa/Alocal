#!/bin/bash
# Run after building the Mac package and the Windows CPU runtime workflow.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
archive="Alocal-$version-Windows-x64.zip"
base=$(mktemp -d "$PWD/.build/win.XXXXXX")
trap 'rm -rf "$base"' EXIT
mkdir -p "$base/Alocal/Licenses"
gh run download "${1:?Windows CPU runtime run ID}" -n llama-win-x64 -D "$base/Alocal"
test -s "$base/Alocal/llama-server.exe"
if [ ! -f .build/node-win.zip ];then
  curl -fsSL https://nodejs.org/dist/v24.24.0/node-v24.24.0-win-x64.zip -o .build/node-win.zip
fi
echo "97cde0e6f2bfc44422cdb37ea507ca06f257b8bd70852ee532d44684e46561fc  .build/node-win.zip" | shasum -a 256 -c -
unzip -p .build/node-win.zip node-v24.24.0-win-x64/node.exe > "$base/Alocal/node.exe"
unzip -p .build/node-win.zip node-v24.24.0-win-x64/LICENSE > "$base/Alocal/Licenses/Node.txt"
cp windows/* .build/agent.mjs "$base/Alocal/"
bash scripts/bundle-pups.sh "$base/Alocal"
sed -i '' "s/__ALOCAL_VERSION__/$version/g" "$base/Alocal/index.html"
cp LICENSE "$base/Alocal/Licenses/Alocal.txt"
cp licenses/*.txt .build/ThirdParty.txt "$base/Alocal/Licenses/"
python3 scripts/licenses.py "$base/Alocal"
(cd "$base" && zip -q -r "$archive" Alocal)
mv "$base/$archive" .build/
(cd .build && shasum -a 256 "$archive" > Windows-SHA256SUMS)
