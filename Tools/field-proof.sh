#!/bin/bash
# Playback study for three compositions that failed on the living-room screen.
# Original phrases only. No Spotify account, real song content or captured audio.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
id="${1:?Supply a simulator UDID}"
case "${2:-TV}" in
  TV) app=.artifacts/DerivedData/Build/Products/Debug-appletvsimulator/AksaraTV.app; width=1280 ;;
  Phone) app=.artifacts/DerivedData/Build/Products/Debug-iphonesimulator/AksaraPhone.app; width=480 ;;
  *) exit 2 ;;
esac
bundle="$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")"
mode="${3:-World}"
base=Field${2:-TV}${mode}25
mkdir -p .artifacts/studies Docs/Proof
if xcrun simctl list devices | grep "$id" | grep -q Shutdown; then xcrun simctl boot "$id"; fi
xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
sleep 1.1
xcrun simctl install "$id" "$app"
instance=$(xcrun simctl launch "$id" "$bundle" --proof --field-study -roomMode "$mode" -readAlong NO --immersive)
echo "$instance"
sleep 1
raw=".artifacts/studies/$base.mov"
movie="Docs/Proof/$base.mp4"
xcrun simctl io "$id" recordVideo --codec=h264 --force "$raw" &
pid=$!
trap 'kill -INT "$pid" 2>/dev/null || true' EXIT
sleep 55.5
kill -INT "$pid"
wait "$pid"
trap - EXIT
# A simulator recording can continue on the Home Screen after an app crash.
if ! kill -0 "${instance##*: }" 2>/dev/null; then echo "Player exited during recording" >&2; exit 1; fi
frames=$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$raw")
if [ "${frames:-0}" -lt 500 ]; then echo "Insufficient frames ($frames)" >&2; exit 1; fi
ffmpeg -loglevel error -y -i "$raw" -an -vf "fps=30,scale=$width:-2:flags=lanczos" -c:v libx264 -crf 17 -pix_fmt yuv420p -movflags +faststart "$movie"
if [ "${2:-TV}" = "Phone" ]; then tile="6x3"; side=138; else tile="4x5"; side=280; fi
ffmpeg -loglevel error -y -i "$movie" -vf "fps=1/3,scale=$side:-2,format=yuvj420p,tile=$tile:padding=2" -frames:v 1 -q:v 2 ".artifacts/studies/$base.jpg"
echo "$movie · $frames frames"
