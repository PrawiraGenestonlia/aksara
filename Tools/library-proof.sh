#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
dir=Packages/AksaraKit/.build/debug
mkdir -p .artifacts
xcrun swiftc -parse-as-library -swift-version 6 -I "$dir" -L "$dir" -lAksaraServices -lAksaraKit \
    Tests/Integration/LibraryProof.swift -o .artifacts/LibraryProof
python3 - <<'PY'
from Tools.configure import settings, ROOT
import os
try:
    value = settings(ROOT / ".env", os.environ).get("AKSARA_LRCLIB_APP_ID")
except ValueError as error:
    raise SystemExit(str(error))
if not value:
    raise SystemExit("Set AKSARA_LRCLIB_APP_ID in .env before running the live test.")
os.environ["AKSARA_LRCLIB_APP_ID"] = value
os.execv(".artifacts/LibraryProof", ["LibraryProof"])
PY
