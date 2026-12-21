#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/{Brand,Stage,Direction}.swift Apps/Shared/Art/*.swift Tests/Integration/ArtProof.swift -o .artifacts/ArtProof
.artifacts/ArtProof
ffmpeg -loglevel error -i Docs/Proof/Scenes/%02d.jpg -vf 'scale=300:168,tile=6x9:padding=4:color=0x111415' -frames:v 1 -q:v 2 -y Docs/Proof/All14.jpg
ffmpeg -loglevel error -i .artifacts/han%02d.jpg -vf 'scale=116:250,tile=9x6:padding=3' -frames:v 1 -q:v 2 -y .artifacts/han14sheet.jpg
ffmpeg -loglevel error -i .artifacts/long%02d.jpg -vf 'scale=252:142,tile=6x9:padding=3' -frames:v 1 -q:v 2 -y .artifacts/long14sheet.jpg
ffmpeg -loglevel error -i .artifacts/pair%02d.jpg -vf 'scale=260:146,tile=6x9:padding=3' -frames:v 1 -q:v 2 -y Docs/Proof/Han14.jpg
