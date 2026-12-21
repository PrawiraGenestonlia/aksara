#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -swift-version 6 -I "$dir" -L "$dir" -lAksaraKit -D AKSARA_LOOPBACK Apps/Receiver/Receiver.swift Apps/Shared/Link.swift Tests/Integration/Loopback.swift -o .artifacts/Loopback
.artifacts/Loopback
