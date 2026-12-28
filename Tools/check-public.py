"""Inspect the Git index, including binary assets. Never display matched values."""
from pathlib import Path, PurePosixPath
import os
import re
import subprocess
import sys

from configure import ROOT, settings


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def check():
    configured = settings(ROOT / ".env", {})
    # Also check IDs supplied through environment overrides.
    # A boolean is public build syntax. Continue checking every private ID,
    # including IDs that also appear in the environment.
    configured_values = {value for group in (configured, settings(ROOT / ".env", os.environ))
                         for key, value in group.items() if key != "AKSARA_APPLE_MUSIC"}
    configured_values.discard("local.aksara")
    strings = {value.encode() for value in configured_values}
    fields = git("ls-files", "--stage", "-z").split(b"\0")
    suspicious = 0
    for field in fields:
        if not field:
            continue
        metadata, raw_path = field.split(b"\t", 1)
        mode, oid, stage = metadata.split()
        path = PurePosixPath(os.fsdecode(raw_path))
        reason = None
        if mode not in (b"100644", b"100755") or stage != b"0":
            reason = "unexpected link, submodule or unresolved merge"
        elif any(part in (".artifacts", ".build", "xcuserdata", "Build", "DerivedData")
                 for part in path.parts) or path.parts[:2] == ("Docs", "Proof"):
            reason = "local build or capture"
        elif path.name.lower().startswith(".env") and str(path) != ".env.example":
            reason = "environment file"
        elif path.suffix.lower() in {
            ".key", ".pem", ".p8", ".p12", ".pfx", ".cer", ".mobileprovision",
            ".provisionprofile", ".keychain", ".keychain-db", ".log", ".har", ".ips",
            ".xcconfig",
        } and str(path) != "Config/Shared.xcconfig":
            reason = "private material or machine configuration"
        else:
            data = git("cat-file", "blob", oid)
            if any(v in data or v in raw_path for v in strings):
                reason = "a value from local configuration"
            elif re.search(rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----", data):
                reason = "private key"
            elif re.search(rb"/Users/[a-zA-Z0-9._-]+/|/private/var/(?:folders|containers)/", data):
                reason = "personal filesystem path"
            elif re.search(rb"(?i)\b(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{30,}", data):
                reason = "possible GitHub token"
            elif str(path) == ".env.example" and any(
                line.strip() and not line.strip().startswith(b"#") and line.partition(b"=")[2].strip()
                for line in data.splitlines()
            ):
                reason = "example has a nonempty setting"
            elif path.suffix in (".pbxproj", ".xcconfig") and re.search(
                rb"\b(?:AKSARA_(?:SPOTIFY_CLIENT_ID|LRCLIB_APP_ID|APP_ID)|DEVELOPMENT_TEAM)"
                rb"[ \t]*=[ \t]*['\"]?[a-zA-Z0-9_-]{8,}", data
            ):
                reason = "embedded build identifier"
        if reason:
            label = "<redacted filename>" if any(v in raw_path for v in strings) else str(path)
            print(f"Review {label}: {reason}", file=sys.stderr)
            suspicious += 1
    if suspicious:
        raise SystemExit(1)
    print(f"Checked {len(fields)-1} staged files for local configuration and private paths.")


if __name__ == "__main__":
    try:
        check()
    except (ValueError, OSError) as error:
        raise SystemExit(str(error))
