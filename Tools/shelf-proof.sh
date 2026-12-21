#!/bin/bash
# Exercise the real shelf, transition, playback confirmation and lyric renderer
# with only the simulator's local, original demo tracks.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
id="${1:?Supply the UDID of a tvOS simulator}"
app=.artifacts/DerivedData/Build/Products/Debug-appletvsimulator/AksaraTV.app
test -s "$app/default.metallib"
bundle="$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")"
if xcrun simctl list devices | grep "$id" | grep -q Shutdown; then xcrun simctl boot "$id"; fi
xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
sleep 1
xcrun simctl install "$id" "$app"
sleep 2
instance=$(xcrun simctl launch --terminate-running-process "$id" "$bundle" --proof --preview-library --shelf-tour --initial-gallery --intro)
echo "$instance"
raw=.artifacts/shelf25.mov
mkdir -p Docs/Proof
sleep 1.45
xcrun simctl io "$id" recordVideo --codec=h264 --force "$raw" &
rec=$!
trap 'kill -INT "$rec" 2>/dev/null || true' EXIT
sleep 26
kill -INT "$rec"
wait "$rec"
trap - EXIT
# A simulator recording can continue on the Home Screen after an app crash.
if ! kill -0 "${instance##*: }" 2>/dev/null; then echo "Player exited during recording" >&2; exit 1; fi
ffmpeg -loglevel error -y -i "$raw" -an -vf 'fps=30,scale=1280:-2:flags=lanczos,fade=in:d=0.35,fade=out:st=24.5:d=0.65' \
  -c:v libx264 -crf 17 -pix_fmt yuv420p -movflags +faststart Docs/Proof/Shelf25.mp4
ffmpeg -loglevel error -i Docs/Proof/Shelf25.mp4 -vf 'fps=2,scale=274:-2,tile=5x10:padding=3' -frames:v 1 -q:v 2 -y .artifacts/shelffilm25.jpg
