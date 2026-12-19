#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PWD/.build/bin:$PATH"
bun install --frozen-lockfile --ignore-scripts
bash runtime.sh
bash pack.sh
python3 notices.py
app=".build/Alocal.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res/Licenses"
cp Info.plist "$app/Contents/"
swift Icon.swift
iconutil -c icns .build/Alocal.iconset -o "$res/Alocal.icns"
swiftc -parse-as-library -O -target arm64-apple-macos14.0 Alocal.swift Settings.swift Markdown.swift Workspace.swift Agents.swift Memory.swift Updates.swift Panels.swift Preview.swift ActivityLog.swift BrowserActions.swift Research.swift -o "$bin/Alocal"
cp .build/bin/node .build/build/bin/llama-server "$bin/"
cp .build/agent.mjs "$res/"
cp windows/presets.json "$res/"
bash scripts/bundle-pups.sh "$res"
cp LICENSE "$res/Licenses/Alocal.txt"
cp licenses/*.txt .build/ThirdParty.txt "$res/Licenses/"
cp .build/LICENSE "$res/Licenses/Node.txt"
python3 scripts/licenses.py "$res"
for exe in "$bin"/*; do codesign --force --sign - "$exe"; done
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
zipfile=Alocal-$version-macOS-arm64.zip
(cd .build && ditto -c -k --keepParent Alocal.app "$zipfile" && shasum -a 256 "$zipfile" > SHA256SUMS)
