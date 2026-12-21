#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .artifacts
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun swiftc -parse-as-library Apps/Shared/Brand.swift Tools/Icon.swift -o .artifacts/Icon
.artifacts/Icon
iconutil -c icns -o Apps/Mac/Resonance.icns .artifacts/Aksara.iconset
xcrun swiftc -parse-as-library Apps/Shared/Brand.swift Tools/TVIcon.swift -o .artifacts/TVIcon
.artifacts/TVIcon
