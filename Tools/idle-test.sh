#!/bin/bash
# Run the production session state machine against a deterministic in-memory
# transport. The test binary has no real Spotify credentials or URLSession.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p .artifacts
swift build --package-path Packages/AksaraKit
dir=Packages/AksaraKit/.build/debug
python3 - <<'PY'
from pathlib import Path
s = Path('Apps/Streaming/SpotifySession.swift').read_text()
start = s.index('  private let network: URLSession = {')
end = s.index('  }()',start)+len('  }()')
s = s[:start]+'  let network = PlaybackReplies()\n  let desktopFixture = DesktopReplies()'+s[end:]
assert s.count('DesktopSpotify()') == 1
s = s.replace('DesktopSpotify()', 'desktopFixture')
key = 'private var grant = Grant.load()'
assert s.count(key)==1
s=s.replace(key,'private var grant: Grant?')
Path('.artifacts/SessionFixture.swift').write_text(s+'\n'+Path('Tests/Integration/IdlePlayback.swift').read_text())
PY
xcrun swiftc -swift-version 6 -parse-as-library -I "$dir" -L "$dir" -lAksaraServices -lAksaraKit \
  Apps/Streaming/WebLoginCallback.swift .artifacts/SessionFixture.swift -o .artifacts/IdlePlayback
.artifacts/IdlePlayback
