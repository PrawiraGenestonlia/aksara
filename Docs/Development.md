# Working on Aksara

[Start here](../README.md) · [Setup](Setup.md) · [Contribution guide](../CONTRIBUTING.md)

## Work on the exhibition

[Aksara.swift](../Apps/Streaming/Aksara.swift) starts Aksara on each platform. The [welcome screen](../Apps/Streaming/ArtEntrance.swift) offers exhibition and Spotify access. The record shelf also opens the [exhibition controls](../Apps/Streaming/Exhibition.swift). The [original works and clock](../Packages/AksaraKit/Sources/AksaraKit/ArtPiece.swift) run independently of playback.

AksaraServices depends on AksaraKit and contains the provider integrations. Update [the generator](../Tools/project.py) to change target membership. The [exhibition UI tests](../Tests/Art/ExhibitionTests.swift) run alongside the iPhone and TV player tests. Check both entry paths and the [release checklist](Submission.md) before distributing any build.

## Resume from build 26

The reference is version 1.0, build 26. Its Git tag is `build-26`. The public checkpoint has the same Swift, Metal, local model, fonts and artwork as the approved build. Signing and provider settings are intentionally local. The tag identifies source, not a signed binary.

To review the original in a separate directory, run these commands from a clone.

```sh
git fetch origin --tags
git show --no-patch build-26
git worktree add --detach ../aksara-build-26 build-26
cd ../aksara-build-26
swift test --package-path Packages/AksaraKit
bash Tools/build.sh TV
```

To keep changes made in that worktree, use `git switch -c experiment/theatre-light`. For ordinary work, branch from the latest `main`. Compare with the reference using `git diff build-26 -- Apps/Shared/Art`. Local configuration belongs to each worktree. A fresh checkout starts in offline mode.

**Visual reference.** Run [the Velvet Theatre preview](Setup.md#preview-velvet-theatre-from-terminal) with pair 20. Inspect the piano lid, the reflected letters, the change from italic to bold on the returning line and the continuous light during the vocal break. Check the same cue on a [phone](Images/velvet-theatre-phone.jpg) and [television](Images/velvet-theatre.jpg). The [World sheet](Images/worlds.jpg) reads left to right in rows of six, starting at 0.

## Follow a song through the code

| Question | First files to read |
| --- | --- |
| Which app starts? | [Aksara.swift](../Apps/Streaming/Aksara.swift) is the common entry point. [Tools/project.py](../Tools/project.py) lists every source and resource used by each target. |
| Which service owns the controls? | [ListeningSession.swift](../Apps/Streaming/ListeningSession.swift) selects one source for the shelf, player, lyric clock, external displays and Mac mini player. It drops late responses and clears output on source changes. With Apple Music disabled, the app uses SpotifySession directly. |
| How does Apple Music play? | [AppleMusicClient.swift](../Apps/Streaming/AppleMusicClient.swift) wraps MusicKit, preserves playlist entry identity and samples the native player while visible. [AppleMusicPreview.swift](../Apps/Streaming/AppleMusicPreview.swift) provides a silent player in Debug previews. |
| How does a track change? | [SpotifySession.swift](../Apps/Streaming/SpotifySession.swift) polls, authorizes and controls the player. [PlaybackSequence.swift](../Packages/AksaraKit/Sources/AksaraServices/PlaybackSequence.swift) filters stale replies. [RecordPlayer.swift](../Apps/Streaming/RecordPlayer.swift) stages the swap. |
| Where are the sleeves and speaker choices? | [CollectionView.swift](../Apps/Streaming/CollectionView.swift), [OutputPicker.swift](../Apps/Streaming/OutputPicker.swift) and [MusicLibrary.swift](../Packages/AksaraKit/Sources/AksaraServices/MusicLibrary.swift). |
| Which words are current? | [NowPlaying.swift](../Apps/Streaming/NowPlaying.swift) joins the track, clock, selected recording and view. [LyricsLibrary.swift](../Packages/AksaraKit/Sources/AksaraServices/LyricsLibrary.swift) resolves lyrics. [Import.swift](../Packages/AksaraKit/Sources/AksaraKit/Import.swift), [Phrasing.swift](../Packages/AksaraKit/Sources/AksaraKit/Phrasing.swift) and [Choreography.swift](../Packages/AksaraKit/Sources/AksaraKit/Choreography.swift) prepare timed text. |
| Who picks the art? | [LocalDirection.swift](../Apps/Streaming/LocalDirection.swift), [MiniLM.swift](../Apps/Streaming/MiniLM.swift), [Direction.swift](../Apps/Shared/Direction.swift) and [ScenePair.swift](../Apps/Shared/Art/ScenePair.swift) rank paired designs. The on-device Foundation Models path is optional on Mac and iOS. |
| Where does type become a picture? | [Typesetter.swift](../Apps/Shared/Art/Typesetter.swift) lays out runs. [KineticType.swift](../Apps/Shared/Art/KineticType.swift) drives the Metal view. [Letterpress.metal](../Apps/Shared/Art/Letterpress.metal) controls the moving type, [Light.metal](../Apps/Shared/Art/Light.metal) the Gallery effects and [Worlds.metal](../Apps/Shared/Art/Worlds.metal) the scenes. |
| How do lyrics reach another display? | [StageOutput.swift](../Apps/Streaming/StageOutput.swift) shares the selected score, art and calibration with the PiP and external displays. [PhonePicture.swift](../Apps/Streaming/PhonePicture.swift) feeds AVKit PiP. [StageFilm.swift](../Apps/Streaming/StageFilm.swift) draws into Metal video textures. [MacFilm.swift](../Apps/Streaming/MacFilm.swift) supplies the native AirPlay picker with playable H.264 clips. |
| What controls the TV frame rate? | [StageBudget.swift](../Packages/AksaraKit/Sources/AksaraKit/StageBudget.swift) uses completed GPU times to adjust scenery resolution. The last Metal pass samples the lettering at full resolution. |
| What keeps the TV awake? | The foreground scene in [Aksara.swift](../Apps/Streaming/Aksara.swift) owns the [TV display timer](../Apps/Streaming/PlaybackDisplay.swift). [RemoteTests.swift](../Tests/TV/RemoteTests.swift) checks the four-hour default, expiration, renewal, app switching and handoffs. The Debug TV simulator can shorten timed intervals to seven seconds with `--short-idle-test` and expose the actual UIKit idle flag with `--idle-audit`. |
| Where is the phone widget? | [Apps/Drive](../Apps/Drive) has the widget, shortcuts, preferences and shared display state. |

The older Mac player, phone screens and local relay remain for reference and historical tests. They are excluded from the current app schemes. Start in `Apps/Streaming` when tracing live behavior.

## Make changes without losing the baseline

- **Project and version.** Edit `Tools/project.py` first. Update `build_number` for the next shipped build. Run `python3 Tools/project.py` and review the generated project, shared schemes, plists and entitlements together. This generator does not read `.env`. Set private values with `python3 Tools/configure.py` separately.
- **A scene.** Find its numeric ID in `ScenePair.swift`. Keep IDs stable. For a targeted change, isolate the shader and text placement to that ID. The release selects pairs automatically. Revisit a specific pair in a simulator with `--proof --study-pair -studyPair 20` and the view arguments from the setup guide.
- **Scene descriptions.** If reference captions change, regenerate the bundled index with `bash Tools/verse-proof.sh --build-index` and verify it again without the flag. Watch for changes in the other pairs. The model already ships in the repo.
- **Typography.** Include a quick line, a long sentence, Chinese text, a backing voice, an instrumental and a returning hook. Examine entrances and exits too. Fixed frames cannot show a dropped transition.
- **Playback.** Test a double skip, delayed response, paused player, idle player and a speaker change. Check that the previous song never reappears and that the label remains hidden in fullscreen.

## Matching scenes

Each World ID maps to one Gallery print. Keep the World IDs and existing print raw values stable. A switch between modes changes how the pair is drawn without running the matcher again. Six Worlds retain their original type and pigment references through `worldPrint` while their Gallery prints have their own artwork.

| World ID | World | Gallery | Lyric imagery and mood |
| --- | --- | --- | --- |
| 8 | Sector Nine | Fault Line | Dystopian ruins, alarm |
| 23 | Last Broadcast | Dead Air | Undead, dread |
| 44 | Whale Passage | Echolocation | Ocean depths, solitude |
| 45 | Kelp Forest | Sea Silk | Seaweed, calm |
| 47 | Abyssal Light | Blue Hole | Sinking, grief |
| 58 | Floating Islands | Weightless | Drifting, peace |
| 60 | Last Reel | Film Burn | Rewinding a film, nostalgia |
| 61 | Tidal Cathedral | Rose Window | Prayer, reverence |
| 62 | Orchard at Dawn | First Harvest | Orchards, renewal |
| 63 | Midnight Motorway | Overdrive | Headlights, urgency |
| 64 | Fireworks over the Bay | Starburst | Fireworks, celebration |

Live playback ranks repeated imagery, semantic similarity, sentiment and pace with the bundled model. A stable recording seed varies close matches. Cover contrast, system sentiment tags and each device’s previous songs stay out of the ranking. The first lyric interpretation can replace the opening choice even after the record has departed. Later refinements keep the pair. Sector Nine and Last Broadcast require explicit imagery or deliberate selection. A general negative mood cannot trigger them.

Run `bash Tools/verse-proof.sh` after building AksaraKit. The checks include all 65 round trips, 14 short examples across 40 seeds each, and 480 comparisons with different artwork, credits, source duration precision and reveal timing. The iPhone and TV `testFollowNowPlaying` fixture forces an exact lookup miss, delays the search past the opening, then checks for the same Midnight Harbour result as the Mac proof. The second track pauses at two seconds. Its only timed result names the guest in a different field and runs 2.877 seconds longer.

[Lyric matching](../Packages/AksaraKit/Sources/AksaraServices/LyricMatch.swift) prefers exact matches. A missing, mismatched, empty or untimed response can trigger a title and artist search, followed by one shorter query for a guest or film credit. Equivalent punctuation keeps the same edition, so “Song - Acoustic” can match “Song (Acoustic)”. An acoustic release still cannot stand in for a studio one. Transport failures, rate limits and confirmed instrumental results never start a broader search.

Spotify for Mac can put a guest in the title alone. Spotify Connect can repeat the guest in the list of artists. Aksara counts the same guest once and removes the entire featured credit, including its separator, for the shorter query. A conflicting guest rules out the result.

When releases tie, Aksara compares the normalized words and line starts. Agreement requires at least 80% of the lines to align within 350 ms. The strongest group wins, with word timing and self-titled releases preferred when clocks agree. Unresolved conflicts remain available for manual selection.

Aksara checks candidates within 1.8 seconds of the player duration first. Beyond that window, full credits are required. A single eligible timed result can qualify if its album and soundtrack credits match exactly and it contains at least two distinct, usable line starts during playback. The allowed difference is 1.5% of the track length or 3.5 seconds, whichever is shorter. Larger differences and multiple candidates require another release with agreeing timing on at least two lines, up to 3% or six seconds, whichever is shorter. These rules only select an existing timeline. They never stretch lyrics or change playback.

## Check the displays

For the record transition, launch a Debug simulator with `--proof --intro --swap --immersive -roomMode World -readAlong NO`. Watch the switch in both directions. The old words should clear as the camera pulls back into the record. Both pressings should be visible during the exchange. The incoming one opens into the next set. Repeat without `--intro` to test a first-beat entrance. Try Reduce Motion too.

On the iPhone simulator, add `--video-print` to put the real PiP video frames above the stage. On a device, start PiP from the playback options, switch apps, skip in Spotify and return. On Mac, use More → AirPlay, wait for the system picker and select a video receiver. The “On AirPlay” label follows AVPlayer’s external playback state. Check the picture on the receiver and stop from More. The local movies are silent and the app removes them as the queue advances and on stop. A mirrored screen and a dedicated external scene are different paths.

To check picture-in-picture frames on the iPhone simulator, run the **DriveTests/testWorldMovie** UI test. It uses the same pixel buffers as the native player in both the foreground and background paths. After changing a World shader, run `bash Tools/picture-plates.sh Build/Aksara.app/Contents/Resources/default.metallib` against a fresh Mac build. This regenerates all 65 text-free JPEGs used by the iPhone when Metal is unavailable.

Mac PiP uses a silent timing track. A video composition substitutes each frame with the latest artwork in memory. To regenerate the timing track, run the following from the repository root with FFmpeg installed.

```sh
ffmpeg -f lavfi -i color=black:s=640x360:r=20:d=30 -an -c:v libx264 -preset veryfast -pix_fmt yuv420p -g 40 -bf 0 -movflags +faststart -f mp4 Apps/Mac/PictureClock.m4v
```

For color checks, `Tools/verse-proof.sh` samples a mint reference and checks that model refinement preserves the palette. `Tools/world-proof.sh` draws each scene through both Metal paths and compares the mean red, green and blue channels before encoding. It writes the contact sheet to `Docs/Proof/Worlds28.jpg`. These checks cannot measure TV panel settings, HDR tone mapping or wireless latency.

For performance, use a signed Release build on the target TV. Measure the intervals between drawable presentation times, including the 95th percentile. A 30 fps average can conceal alternating 16.7 ms and 50 ms frames. The simulator uses ordinary presentation because it lacks Metal’s minimum-duration presentation call.

### Build 27 measurements

An instrumented Release build ran the Stage view with original timed cues on a fourth-generation Apple TV 4K at 3840 × 2160. Each comparison ran for six seconds. The timing source was the Metal drawable’s reported presentation time. Counts exclude the gap between test scenes. These short tests isolate the renderer from network activity, browsing and playback transitions.

| World | Build 26 fps | Build 27 fps | 95th percentile frame interval, before → after |
| --- | ---: | ---: | ---: |
| Velvet Theatre | 24.05 | 30.06 | 50.0 → 33.4 ms |
| The Observatory | 15.50 | 29.97 | 66.7 → 33.4 ms |
| The Jetty | 9.82 | 29.97 | 116.8 → 33.4 ms |
| Balloon Valley | 13.08 | 29.97 | 83.4 → 33.4 ms |
| Last Tram | 30.32 | 29.97 | 33.4 → 33.4 ms |
| Cherry Blossom | 23.68 | 29.97 | 50.0 → 33.4 ms |
| Kelp Forest | 23.26 | 29.97 | 50.0 → 33.4 ms |
| Palm Cove | 20.72 | 29.97 | 50.0 → 33.4 ms |

A second sweep spent 2.6 seconds in each of the 60 Worlds. The median scene rate was 29.97 fps. One of 4,496 measured intervals exceeded 45 ms. In the two Gallery comparisons, intervals above 45 ms fell from 84 of 356 to 29 of 353. Gallery’s 95th percentile stayed at 50 ms. That is the next place to look for uneven motion.

## Reproduce the checks

Run from the repository root on the development Mac. The proof tools use the Swift package build and the Debug Mac Metal library from the preceding steps.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 -m unittest discover -s Tests/Tools
swift test --package-path Packages/AksaraKit
bash Tools/web-login-test.sh
bash Tools/idle-test.sh
bash Tools/build.sh Mac Phone TV
bash Tools/verse-proof.sh
bash Tools/ink-proof.sh
bash Tools/world-proof.sh
bash Tools/gallery.sh
```

Build 31 passed 77 package tests, including native playback timing, lyric matching, duplicate playlist entries and service isolation. Test both settings of [the Apple Music build flag](Setup.md#apple-music) on the phone and TV simulators. Pass the setting directly to `xcodebuild` for a single run without editing local preferences.

| Build setting | What to check |
| --- | --- |
| `AKSARA_APPLE_MUSIC=NO` (default) | Run `testAppleMusicDisabled` and the Spotify player tests. Check the built app for the absence of `NSAppleMusicUsageDescription` and a MusicKit framework dependency. For Debug builds inspect the executable and its debug dylib. |
| `AKSARA_APPLE_MUSIC=YES` | Run the enabled `testAppleMusic…` tests. Check switching services, remote navigation, lyric views, skip, search, denied permission and subscription errors. |

The enabled Debug simulator uses a silent queue with `--proof --apple-proof`. Add `--apple-playing` to join a track in progress or `--apple-unavailable` to test a failed selection. [TimingDesk.swift](../Apps/Streaming/TimingDesk.swift) supplies original timed text through a simulated LRCLIB response. This exercises request construction, matching and rendering without streaming audio or testing a subscriber account.

After `bash Tools/build.sh Mac Phone TV`, verify the finished apps independently of your local configuration. The check reads each bundle’s privacy key and linked frameworks. It also checks that Drive stays independent of MusicKit. Use `--expect YES` only for an intentionally enabled build.

```sh
products=.artifacts/DerivedData/Build/Products
python3 Tools/check-music-build.py --expect NO \
  "$products/Debug/AksaraMac.app" \
  "$products/Debug-iphonesimulator/AksaraPhone.app" \
  "$products/Debug-appletvsimulator/AksaraTV.app"
```

To check the signed Mac App ID in a MusicKit-enabled Debug build, use `open -nW --stdout "$PWD/.artifacts/music-check.log" /path/to/AksaraMac.app --args --check-music-service`. Use the built app bundle so macOS can identify the permission requester. Append `--request-music-access` only when the person at the Mac wants the permission prompt. The log reports the developer service result without printing a token, requesting library data or starting playback. See [setup](Setup.md#apple-music) if it fails.

Build 29 passed 73 package tests. To reproduce the line transition check, run `bash Tools/ink-proof.sh` after building the Mac app. It renders 26,910 frames across three screen shapes, including 7,020 pairs sampled just before and after the gesture switch and the start of the exit. Each pair spans 20 microseconds. A change in glyph coverage greater than 0.5% of the original ink flags a jump. The build 29 run found zero jumps, missing poses or bezel violations.

The pose check happens before final scene projection. A separate geometry test checks the moving aperture against 6,060 camera positions in wide, square and portrait layouts. The last two commands use FFmpeg for the sheets. The 65 reference frames in `.artifacts/worlds` are also assembled into `Docs/Proof/Worlds28.jpg`. Compare the results on the same hardware and SDK where possible. Keep raw recordings and local reports private.

For comparison, build 28 exercised 73 package tests, 65 distinct animated Gallery prints and 12,870 Metal type poses. Build 26 passed 68 package tests, 96 simulated authentication callbacks, six idle and handoff cases, 324 Metal layouts and 11,286 type poses at three sizes.

For TV focus and fullscreen behavior, choose **AksaraTV** with a tvOS simulator and press **⌘U**. The extended fullscreen test watches the idle state for over two minutes. For the phone widget, use the **AksaraPhone** scheme with an iOS 27 simulator and the default bundle prefix. A system shortcut test looks for that specific identifier.

For two silent recordings of the same text, install FFmpeg and set the simulator identifier as described in [Setup](Setup.md). This command installs the Debug build on that simulator and records both Gallery and World.

```sh
bash Tools/pair-proof.sh "$TV_SIMULATOR_UDID" TV 20
```

Find the movies in `.artifacts/studies/TV-20/`. To record a portrait comparison, pass an iPhone simulator ID and `Phone 20` instead. `Tools/library-proof.sh` is an optional network check that sends a fixed sample lookup to LRCLIB and prints counts. It is separate from the offline checks.

## Bundled materials

- [MiniLM notice](../Apps/Language/NOTICE.txt) and [Apache 2.0 license](../Apps/Language/LICENSE.txt). [pack-model.py](../Tools/pack-model.py) validates the pinned source weights and vocabulary before quantizing. A normal build reads the included `MiniLM.q8`, vocabulary and scene index.
- [Instrument Serif](../Apps/Type/InstrumentSerif-OFL.txt) and [Manrope](../Apps/Type/Manrope-OFL.txt) are the active typefaces. The historical [Bebas](../Fonts/Bebas-OFL.txt) and [Cormorant](../Fonts/Cormorant-OFL.txt) fonts have their own notices.
- The offline fixtures use original text. [compose.py](../Tools/compose.py) creates the three instrumental sketches in [Samples](../Samples). Keep third-party lyrics, music, account screenshots and library exports out of fixtures.
- The licenses alongside the model and fonts apply to those materials. The repository does not currently specify a separate open-source license for Aksara’s own code.
