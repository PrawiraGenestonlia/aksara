#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -O -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/Direction.swift Apps/Shared/Art/{Edition,ScenePair,Typesetter}.swift Tests/Integration/InkBounds.swift -o .artifacts/InkBounds
.artifacts/InkBounds .artifacts/DerivedData/Build/Products/Debug/AksaraMac.app/Contents/Resources/default.metallib
