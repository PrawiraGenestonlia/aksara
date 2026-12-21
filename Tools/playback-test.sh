#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts/PlaybackCheck
ditto Samples .artifacts/PlaybackCheck/Samples
xcrun swiftc -swift-version 6 -D AKSARA_PLAYBACK_TEST -I "$dir" -L "$dir" -lAksaraKit Apps/Mac/{Player,Library}.swift Tests/Integration/Playback.swift -o .artifacts/PlaybackCheck/Playback
.artifacts/PlaybackCheck/Playback
