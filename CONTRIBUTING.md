# Contributing to Aksara

Aksara is designed for a living-room screen first. A good change stays legible from the sofa, keeps its timing through a skip, and still makes sense in portrait. Use the [offline simulator demo](README.md#try-it-without-an-account) to work without sharing any provider accounts.

## Getting started

1. Open an issue for a large design change or new dependency. For a bug, include platform, app build, view, reproduction steps, expected behavior and what you saw. If a scene is involved, include its pair number and a rough time in the sample.
2. Fork the repo, clone your fork and branch from `main`. Keep `build-26` as a stable comparison point.
3. Follow [Setup](Docs/Setup.md). Use original test material. There is no need for anyone else’s app IDs, account, signing profile or production data.
4. Keep one change per pull request. If you change project membership, edit `Tools/project.py`, regenerate the project and include the generated files. The [code map](Docs/Development.md#follow-a-song-through-the-code) points to the active implementations.

## What to check

Run the following from the repo root with Xcode selected.

```sh
python3 -m unittest discover -s Tests/Tools
swift test --package-path Packages/AksaraKit
bash Tools/build.sh Mac Phone TV
```

| If you touched | Also exercise |
| --- | --- |
| Sign-in or playback | `bash Tools/web-login-test.sh` and `bash Tools/idle-test.sh`. Check skips, pauses, handoffs and an unavailable speaker. |
| Music sources or build settings | [Test both Apple Music configurations](Docs/Development.md#reproduce-the-checks). Check the packaged apps with `python3 Tools/check-music-build.py --expect NO path/to/App.app` for the default build. |
| Scenes, text or motion | Run the [Metal and model checks](Docs/Development.md#reproduce-the-checks). Compare the same pair and timestamp on TV and phone. Look for clipped glyphs, sudden flashes, changes during a rest and reduced-motion behavior. |
| Shelf or controls | Run **AksaraTV** tests with ⌘U. Use the remote to open and close a record, load another page, enter fullscreen and return to the same selection. |
| Widget or shortcuts | Run the **AksaraPhone** tests in an iOS 27 simulator with the default prefix. Check that signing and account state stay separate from the widget display. |

If a check requires hardware you don’t have, say which part remains unverified.

## Before publishing

Stage only the intended files. These commands examine the Git index.

```sh
git diff --cached --stat
git diff --cached
python3 Tools/check-public.py
# If Gitleaks 8 is installed
gitleaks git --staged --redact --no-banner
```

The project check looks for local settings, credentials in common formats, private paths and build artifacts, including in binary blobs. It complements manual review. The only tracked environment file should be the blank `.env.example`. Never attach the real file, generated Xcode settings, device logs, login links, private keys, Apple team IDs, device identifiers, raw captures or screenshots of a real library.

If a credential was ever pushed, revoke or rotate it immediately and notify the maintainer privately. Do not paste the value into a public report. Removing the latest copy alone leaves the earlier commit accessible.

## Pull request notes

- Explain the problem, the change and which platforms it affects.
- List checks and results. For a visual change include before and after frames or a short silent clip using the offline fixture. Give the mode, pair ID, orientation and time so someone else can reproduce it.
- Explain any new network request, permission, dependency or bundled asset. Include applicable notices. Preserve local rendering and the independent TV experience.
- Confirm there are no personal settings or third-party song lyrics in the patch.
