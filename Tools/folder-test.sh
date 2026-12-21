#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit Apps/Mac/Library.swift Tests/Integration/Folder.swift -o .artifacts/Folder
.artifacts/Folder
