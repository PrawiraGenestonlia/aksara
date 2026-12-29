#!/bin/bash
set -eu
umask 077
cd "$(dirname "$0")/.."
if [[ $# -eq 0 ]]; then
  python3 Tools/configure.py --require-providers
  CONFIGURATION=Release bash Tools/build.sh Mac
fi
source_app="${1:-.artifacts/DerivedData/Build/Products/Release/AksaraMac.app}"
mkdir -p Build .artifacts
# Validate in place before moving any app.
codesign --verify --deep --strict --verbose=2 "$source_app"
for key in AksaraSpotifyClientID AksaraLyricsAppID; do
  if [[ -z "$(plutil -extract "$key" raw -o - "$source_app/Contents/Info.plist")" ]]; then
    echo "Missing $key. Existing installation unchanged." >&2
    exit 1
  fi
done
if [[ "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw -o - "$source_app/Contents/Info.plist")" != local-aksara-phone-spotify ]]; then
  echo "Expected a release build with the Spotify callback. Existing installation unchanged." >&2
  exit 1
fi
if pgrep -fx "$PWD/Build/Aksara.app/Contents/MacOS/AksaraMac" >/dev/null; then
  echo "Quit the running Aksara app before replacing it." >&2
  exit 1
fi
stage=$(mktemp -d .artifacts/package.XXXXXXXX)
# Keep rollback material compressed. A second runnable .app can receive
# Spotify's return URL, even inside a hidden build directory.
if [[ -e Build/Aksara.app ]]; then
  ditto -c -k --keepParent Build/Aksara.app "$stage/Previous.zip"
  mv "$stage/Previous.zip" .artifacts/Previous.zip
fi
source_dir=$(cd "$(dirname "$source_app")" && pwd -P)
case "$source_dir/$(basename "$source_app")" in
  "$PWD"/.artifacts/*/Build/Products/Release/AksaraMac.app)
    mv "$source_app" "$stage/Aksara.app" ;;
  *)
    ditto "$source_app" "$stage/Aksara.app" ;;
esac
codesign --verify --deep --strict "$stage/Aksara.app"
if [[ -e Build/Aksara.app ]]; then mv Build/Aksara.app "$stage/Previous"; fi
if ! mv "$stage/Aksara.app" Build/Aksara.app; then
  if [[ -e "$stage/Previous" ]]; then mv "$stage/Previous" Build/Aksara.app; fi
  exit 1
fi
if [[ -d "$stage/Previous" ]]; then /usr/bin/trash "$stage/Previous"; fi
rmdir "$stage"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$PWD/Build/Aksara.app"
