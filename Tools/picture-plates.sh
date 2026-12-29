#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts Apps/Phone/Worlds
xcrun swiftc -O -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Shared/Direction.swift Apps/Shared/Art/{Edition,ScenePair}.swift Tools/PicturePlates.swift -o .artifacts/PicturePlates
.artifacts/PicturePlates "$1"
