#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
for test in Composer Browser Log; do
    swiftc -D ALOCAL_TEST -parse-as-library Alocal.swift Settings.swift Markdown.swift Workspace.swift Agents.swift Memory.swift Updates.swift Panels.swift Preview.swift ActivityLog.swift BrowserActions.swift Research.swift "tests/${test}Tests.swift" -o ".build/${test}Tests"
    ".build/${test}Tests"
done
