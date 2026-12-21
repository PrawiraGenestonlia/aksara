#!/bin/bash
# Record only the tvOS simulator's local, original sample. No real playback or audio capture.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
id="${1:?Supply the UDID of a tvOS simulator}"
app=".artifacts/DerivedData/Build/Products/Debug-appletvsimulator/AksaraTV.app"
test -s "$app/default.metallib"
bundle="$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")"
mkdir -p .artifacts/proof25 Docs/Proof
if xcrun simctl list devices | grep "$id" | grep -q Shutdown; then
  xcrun simctl boot "$id"
fi
xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl install "$id" "$app"
xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
sleep 1
room="${2:-Gallery}"
instance=$(xcrun simctl launch "$id" "$bundle" --proof --tour --immersive -selectedWorld 1 -roomMode "$room" --exhibit -readAlong NO)
echo "$instance"
sleep 1
raw=".artifacts/proof25/${room}.mov"
xcrun simctl io "$id" recordVideo --codec=h264 --force "$raw" &
rec=$!
trap 'kill -INT "$rec" 2>/dev/null || true' EXIT
sleep 46
kill -INT "$rec"
wait "$rec"
trap - EXIT
# A simulator recording can continue on the Home Screen after an app crash.
if ! kill -0 "${instance##*: }" 2>/dev/null; then echo "Player exited during recording" >&2; exit 1; fi
ffmpeg -loglevel error -y -i "$raw" -an -vf 'fps=30,scale=1280:-2:flags=lanczos,fade=in:d=0.42,fade=out:st=45:d=0.85' \
  -c:v libx264 -crf 17 -pix_fmt yuv420p -movflags +faststart Docs/Proof/${room}25.mp4
ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,duration Docs/Proof/${room}25.mp4
ffmpeg -loglevel error -i Docs/Proof/${room}25.mp4 -vf 'fps=1/2,scale=320:180,format=yuvj420p,tile=4x6:padding=3' -frames:v 1 -q:v 2 -y .artifacts/proof25/${room}.jpg
