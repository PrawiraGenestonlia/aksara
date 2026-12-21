#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
umask 077
python3 Tools/configure.py
for platform in "${@:-Mac}"; do
  case "$platform" in
    Mac) dest='platform=macOS,arch=arm64' ;;
    TV) dest='generic/platform=tvOS Simulator' ;;
    Phone) dest='generic/platform=iOS Simulator' ;;
    *) exit 2 ;;
  esac
  xcodebuild -project Aksara.xcodeproj -scheme "Aksara$platform" -destination "$dest" -configuration "${CONFIGURATION:-Debug}" -derivedDataPath "$PWD/.artifacts/DerivedData" build > ".artifacts/$platform.log" 2>&1 || { grep -E 'error:|warning:|failed|unavailable' ".artifacts/$platform.log" | cut -c1-330 | tail -24; exit 1; }
  tail -3 ".artifacts/$platform.log"
done
