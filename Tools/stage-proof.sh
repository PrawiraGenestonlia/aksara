#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -O -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/Brand.swift Apps/Shared/Stage.swift Apps/Shared/Direction.swift Apps/Shared/Art/*.swift Tests/Integration/StageProof.swift -o .artifacts/StageProof
.artifacts/StageProof
if [[ "${1:-}" == "--video" ]]; then
  .artifacts/StageProof --video | ffmpeg -hide_banner -loglevel error -y -f mjpeg -framerate 30 -i pipe:0 \
    -i "Samples/01 - After Rain.wav" -i "Samples/02 - Paper Birds.wav" -i "Samples/03 - Senja.wav" \
    -filter_complex "[1:a]atrim=0:14,afade=t=out:st=13.8:d=0.2[a];[2:a]atrim=0:8,afade=t=out:st=7.8:d=0.2[b];[3:a]atrim=0:10,afade=t=out:st=9.7:d=0.3[c];[a][b][c]concat=n=3:v=0:a=1[audio]" \
    -map 0:v -map '[audio]' -c:v libx264 -crf 16 -pix_fmt yuv420p -c:a aac -movflags +faststart Docs/Proof/Fallback14.mp4
fi
