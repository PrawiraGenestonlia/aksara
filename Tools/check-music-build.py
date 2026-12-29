"""Check the packaged apps independently of .env and the Xcode build settings."""
import argparse
from pathlib import Path
import plistlib
import subprocess


def check(bundle, enabled):
    mac = (bundle / "Contents" / "Info.plist").is_file()
    root = bundle / "Contents" if mac else bundle
    info = plistlib.loads((root / "Info.plist").read_bytes())
    folder = root / "MacOS" if mac else root
    # In Debug the actual app code can live in a separate dylib.
    binaries = [folder / info["CFBundleExecutable"], *folder.glob("*.dylib")]
    links = subprocess.check_output(["xcrun", "otool", "-L", *binaries])
    # Lyrics follow player metadata. Check the actual products, including
    # extensions, so a stale generated Info.plist or target cannot opt back in.
    for name in ("NSMicrophoneUsageDescription", "NSAudioCaptureUsageDescription"):
        if name in info:
            raise SystemExit(f"{bundle.name} unexpectedly requests {name}.")
    for name in ("ShazamKit", "ScreenCaptureKit", "ReplayKit"):
        if f"/{name}.framework/".encode() in links:
            raise SystemExit(f"{bundle.name} unexpectedly links {name}.")
    if bool(info.get("NSAppleEventsUsageDescription", "").strip()) != mac:
        raise SystemExit(f"{bundle.name} has an unexpected Automation permission configuration.")
    linked = b"/MusicKit.framework/" in links
    key = "NSAppleMusicUsageDescription"
    permission = bool(info.get(key, "").strip()) if enabled else key in info
    if linked != enabled or permission != enabled:
        raise SystemExit(f"{bundle.name} has an unexpected MusicKit dependency or privacy key.")
    print(f"{bundle.name} build {info['CFBundleVersion']} passed with MusicKit "
          f"{'enabled' if enabled else 'disabled'} and no capture permissions.")
    for extension in (root / "PlugIns").glob("*.appex"):
        check(extension, False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expect", choices=("YES", "NO"), default="NO",
                        help="Expected AKSARA_APPLE_MUSIC value (default NO)")
    parser.add_argument("apps", type=Path, nargs="+")
    args = parser.parse_args()
    for app in args.apps:
        check(app, args.expect == "YES")
