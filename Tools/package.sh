#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
if [[ $# -eq 0 ]]; then
  python3 Tools/configure.py --require-providers
  CONFIGURATION=Release bash Tools/build.sh Mac
fi
source_app="${1:-.artifacts/DerivedData/Build/Products/Release/AksaraMac.app}"
mkdir -p Build .artifacts
stage=$(mktemp -d .artifacts/package.XXXXXXXX)
ditto "$source_app" "$stage/Aksara.app"
codesign --verify --deep --strict --verbose=2 "$stage/Aksara.app"
for key in AksaraSpotifyClientID AksaraLyricsAppID; do
  if [[ -z "$(plutil -extract "$key" raw -o - "$stage/Aksara.app/Contents/Info.plist")" ]]; then
    echo "Missing $key. Existing installation unchanged." >&2
    exit 1
  fi
done
# Replace the entire bundle so obsolete resources cannot invalidate its signature.
if [[ -e Build/Aksara.app ]]; then
  mv Build/Aksara.app "$stage/Previous.app"
  echo "Previous version saved at $stage/Previous.app"
fi
if ! mv "$stage/Aksara.app" Build/Aksara.app; then
  if [[ -e "$stage/Previous.app" ]]; then mv "$stage/Previous.app" Build/Aksara.app; fi
  exit 1
fi
