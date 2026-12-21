#!/bin/bash
# Both takes use the same original sample and clock. Run against a simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
id="${1:?tvOS or iOS simulator UDID}"
case "${2:-TV}" in
  TV) app=.artifacts/DerivedData/Build/Products/Debug-appletvsimulator/AksaraTV.app; width=1280 ;;
  Phone) app=.artifacts/DerivedData/Build/Products/Debug-iphonesimulator/AksaraPhone.app; width=480 ;;
  *) exit 2 ;;
esac
bundle="$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")"
pair="${3:-9}"
dir=".artifacts/studies/${2:-TV}-$pair"
mkdir -p "$dir" Docs/Proof
if xcrun simctl list devices | grep "$id" | grep -q Shutdown; then xcrun simctl boot "$id"; fi
xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl install "$id" "$app"
for mode in Gallery World; do
  xcrun simctl terminate "$id" "$bundle" 2>/dev/null || true
  sleep 1.2
  instance=$(xcrun simctl launch "$id" "$bundle" --proof --study-pair -studyPair "$pair" -roomMode "$mode" -readAlong NO --immersive)
  echo "$instance"
  sleep 0.96
  xcrun simctl io "$id" recordVideo --codec=h264 --force "$dir/$mode.mov" &
  pid=$!
  trap 'kill -INT "$pid" 2>/dev/null || true' EXIT
  sleep 40
  kill -INT "$pid"
  wait "$pid"
  trap - EXIT
  # A simulator recording can continue on the Home Screen after an app crash.
  if ! kill -0 "${instance##*: }" 2>/dev/null; then echo "Player exited during recording" >&2; exit 1; fi
  frames=$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$dir/$mode.mov")
  if [ "${frames:-0}" -lt 300 ]; then echo "Incomplete $mode recording ($frames frames)" >&2; exit 1; fi
  ffmpeg -loglevel error -y -i "$dir/$mode.mov" -an -vf "fps=30,scale=$width:-2:flags=lanczos" -c:v libx264 -crf 17 -pix_fmt yuv420p -movflags +faststart "$dir/$mode.mp4"
  ffmpeg -loglevel error -y -i "$dir/$mode.mp4" -vf "fps=1/4,scale=300:-2,format=yuvj420p,tile=5x2:padding=3" -frames:v 1 -q:v 2 "$dir/$mode.jpg"
done
echo "$dir"
