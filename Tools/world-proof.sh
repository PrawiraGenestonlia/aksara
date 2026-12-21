#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts/worlds Docs/Proof
xcrun swiftc -O -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/Direction.swift Apps/Shared/Art/{Edition,ScenePair,Typesetter}.swift Tests/Integration/WorldProof.swift -o .artifacts/WorldProof
.artifacts/WorldProof .artifacts/DerivedData/Build/Products/Debug/AksaraMac.app/Contents/Resources/default.metallib
ffmpeg -loglevel error -i .artifacts/worlds/%02d.jpg -vf 'scale=384:216,tile=6x10:padding=5:color=0x16161b' -frames:v 1 -q:v 2 -y Docs/Proof/Worlds26.jpg
sips -Z 1432 Docs/Proof/Worlds26.jpg --out .artifacts/world-sheet.jpg >/dev/null
