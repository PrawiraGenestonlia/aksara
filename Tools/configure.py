"""Validate local settings without sourcing .env or editing tracked Xcode files."""
import argparse
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
RULES = {
    "AKSARA_SPOTIFY_CLIENT_ID": r"[a-fA-F0-9]{32}",
    "AKSARA_LRCLIB_APP_ID": r"[a-zA-Z0-9_-]{8,128}",
    "DEVELOPMENT_TEAM": r"[A-Z0-9]{10}",
    "AKSARA_BUNDLE_PREFIX": r"[a-zA-Z][a-zA-Z0-9-]*(?:\.[a-zA-Z0-9][a-zA-Z0-9-]*)+",
    "AKSARA_APP_ID": r"[a-zA-Z][a-zA-Z0-9-]*(?:\.[a-zA-Z0-9][a-zA-Z0-9-]*)+",
    "AKSARA_APPLE_MUSIC": r"YES|NO",
}


def settings(path, environ):
    values = {}
    if path.is_file():
        for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            key, sep, value = line.partition("=")
            key = key.strip()
            if not sep or key not in RULES or key in values:
                raise ValueError(f"Check .env line {number}. Use each name in .env.example once.")
            values[key] = value.strip()
    result = {}
    for key, pattern in RULES.items():
        value = environ.get(key, values.get(key, ""))
        if value:
            if not re.fullmatch(pattern, value):
                if key == "AKSARA_APPLE_MUSIC":
                    raise ValueError("Invalid AKSARA_APPLE_MUSIC. Use YES, NO or leave it blank.")
                raise ValueError(f"Invalid {key}. Use a literal ID without quotes or spaces.")
            result[key] = value
    return result


def configure(root, values):
    folder = root / ".artifacts"
    folder.mkdir(mode=0o700, exist_ok=True)
    target = folder / "Local.xcconfig"
    content = "".join(f"{key} = {value}\n" for key, value in values.items())
    # Write atomically. Never leave old identifiers active after a reset.
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=folder, delete=False) as f:
        f.write(content)
    os.replace(f.name, target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-providers", action="store_true")
    args = parser.parse_args()
    try:
        config = settings(ROOT / ".env", os.environ)
        if args.require_providers:
            for key in ("AKSARA_SPOTIFY_CLIENT_ID", "AKSARA_LRCLIB_APP_ID"):
                if not config.get(key):
                    raise ValueError(f"Set {key} in .env before packaging.")
        configure(ROOT, config)
    except (ValueError, OSError) as error:
        parser.exit(1, f"{error}\n")
    print("Configured Xcode with " + (", ".join(config) or "offline defaults"))
