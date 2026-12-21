#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -O -swift-version 6 -Xcc -DACCELERATE_NEW_LAPACK -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/Direction.swift Apps/Shared/Art/{Edition,Typesetter,ScenePair}.swift Apps/Streaming/{LocalDirection,MiniLM,CoverDirection}.swift Tests/Integration/VerseProof.swift -o .artifacts/VerseProof
.artifacts/VerseProof "$@"
