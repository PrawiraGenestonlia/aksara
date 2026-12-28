#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .artifacts
swift build --package-path Packages/AksaraKit
dir=Packages/AksaraKit/.build/debug
xcrun swiftc -O -swift-version 6 -Xfrontend -enable-actor-data-race-checks \
  -I "$dir" -L "$dir" -lAksaraServices -lAksaraKit Apps/Streaming/WebLoginCallback.swift \
  Tests/Integration/WebLoginProof.swift -o .artifacts/WebLoginProof
.artifacts/WebLoginProof
