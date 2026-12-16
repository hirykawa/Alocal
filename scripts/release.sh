#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
tag="v$version"
[[ $(git rev-parse "$tag^{commit}") == $(git rev-parse HEAD) ]]
[[ -z $(git status --porcelain) ]]
./build.sh
swift scripts/sign-update.swift "$version"
swiftc -parse-as-library Updates.swift tests/UpdateTests.swift -o .build/update-tests
.build/update-tests
gh release create "$tag" ".build/Alocal-$version-macOS-arm64.zip" .build/SHA256SUMS .build/Alocal-update.json --verify-tag --title "Alocal $version" --notes-file "${1:?provide a release notes path}"
