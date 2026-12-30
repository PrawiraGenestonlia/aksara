# Aksara — Immersive Art for Music

Turn a living room into an exhibition of moving type, light and landscapes. Watch a line rise with the morning balloons, follow words through a kelp forest, or give Aksara a line of your own. On-device language analysis helps choose the scene and colours. SwiftUI and Metal draw it in real time on **Apple TV, Mac and iPhone**.

![Velvet Theatre on Apple TV. The words “Carry the light” hang above a grand piano and reflect across the floorboards.](Docs/Images/velvet-theatre.jpg)

**Mac build 41 · iPhone and Apple TV build 35** · [Try the exhibition](#try-it-without-an-account) · [Release readiness](Docs/Submission.md) · [Set up a device](Docs/Setup.md) · [Code guide](Docs/Development.md) · [Contribute](CONTRIBUTING.md)

**One app on three platforms.** Aksara includes the exhibition, personal text and a Spotify record shelf. Spotify handles playback and LRCLIB supplies timed lyrics. Apple Music is [off by default](Docs/Setup.md#apple-music). The live integration is in development, pending [service permissions and rights](Docs/SpotifyReview.md) for public release.

## Try it without an account

Open `Aksara.xcodeproj`, choose **AksaraTV**, **AksaraPhone** or **AksaraMac** and run with **⌘R**. Choose **Enter exhibition** for eight original works on a loop. From inside, choose **Write a line** to make a piece of your own. Try “The last tram carries the rain home”. Select the view name to switch between World, Midnight and Gallery. Hide the controls with the diagonal arrows. Tap, click or press Select to reveal them.

On Mac, press **Return** or choose **Open Live Gallery** to read the song and playback position from the Spotify desktop app. This uses macOS Automation and needs no Spotify sign-in in Aksara. Control playback in Spotify. World, Midnight and Gallery share one layout. Move the pointer to reveal the track and progress. Open **…** at the upper right to see the scene name, change modes, adjust lyrics or enter **Focus**. Signing in adds playback buttons below the track and **Go to playlists** in the menu. Other devices use a connected player. Aksara never records audio or the screen. [How Now Playing works](Docs/Setup.md#now-playing).

For playlists, albums and playback controls, choose **Sign in to Spotify** on Mac or **Open Live Gallery** on iPhone and Apple TV. Playback control requires Spotify Premium. On Mac you can also sign in from **… → Advanced Settings** in Live Gallery. A new Mac sign-in opens your library. Select **Live Gallery** or press **⌘L** to see the current song. On iPhone and Apple TV, a new sign-in opens Live Gallery. Choose **… → Go to playlists** to browse or **Open library** when idle. The waveform on the record shelf takes you back to Live Gallery. Once connected, use the framed picture button on the record shelf to revisit the exhibition. It runs on its own clock.

### Reproduce a specific scene in the simulator

1. On an Apple silicon Mac, install Xcode with the Metal Toolchain and a tvOS or iOS simulator runtime. The project uses Xcode 27.3. The command-line tools also use Python 3.
2. Clone this repository and open `Aksara.xcodeproj`. Choose **AksaraTV** and an Apple TV simulator, or **AksaraPhone** and an iPhone simulator.
3. In **Product → Scheme → Edit Scheme → Run → Arguments**, add the following launch arguments **one item per row**, using Debug. Run with **⌘R**.

```text
--proof
--study-pair
-studyPair
20
-roomMode
World
-readAlong
NO
--immersive
```

You should see **Velvet Theatre**. Watch the reflection under the first phrase, the pause around 20 seconds, then the heavier return of the refrain around 27 seconds. [Compare the portrait composition](Docs/Images/velvet-theatre-phone.jpg).

For the Spotify record shelf, replace the arguments with `--proof`, `--preview-library` and `--idle`. In a build with Apple Music enabled, use `--proof`, `--apple-proof` and `--apple-playing` to join a silent track in progress. Both previews use fictional records. Stop the app between runs. Disable demo arguments before using your own account. The demo switches are simulator-only in normal Debug builds. [Terminal walkthrough and device setup](Docs/Setup.md).

## Using Aksara

Each device connects independently. Spotify can follow playback on another speaker. In builds with both services, switch from **Settings → Music source**. Each device remembers the choice. Each service has its own **Show lyrics** setting.

### Apple Music (optional development setting)

Choose **Use Apple Music** and allow Media & Apple Music access. Browse your playlists, albums and songs. Use **Find → Apple Music** to search the catalog in the selected category. Open a sleeve to start the whole record or pick a track. The turntable supports play, pause, skip, seek, shuffle, repeat and a clean fullscreen view.

On iPhone and Apple TV the controls follow the system Music player on that device. On Mac, start music inside Aksara. Apple Music uses a local playback clock on each device. Lyrics start enabled and send track details to LRCLIB for matching. See [MusicKit setup and privacy](Docs/Setup.md#apple-music).

### Spotify

A TV can display a track playing on a different speaker while the Mac stays off. Each installation follows the active Spotify Connect player for that account and draws the lyrics locally. Lyrics start enabled. Aksara remembers an explicit choice to turn them off in Settings. If asked to **Choose speaker**, open Spotify on the intended player and refresh the list.

### Player controls

In Live Gallery, open **…** at the top right. Hover over **Mode** or **Lyrics** on Mac to see the choices. On TV, highlight a row and move left into its choices. On iPhone, tap the row.

| To do this | Use |
| --- | --- |
| Start music | Open a playlist or album sleeve and choose a track. Use **More** for shuffle and repeat. |
| See the current speaker | Choose **… → Playing on**. You can also choose where new music starts. Current playback stays on its speaker. |
| Change the view | In Live Gallery, choose **… → Mode**. **Gallery** animates the type, **World** puts it in a setting and **Midnight** lowers the light. |
| Read along | Choose **… → Lyrics → Sing along** and return with **Show artwork**. |
| Correct a mismatch | Open **… → Lyrics** and choose **Find lyrics** or **Choose another recording…**. **Earlier** and **Later** adjust by 0.1 seconds for the current song and output. |
| Show or hide controls | Click or tap the artwork. On Apple TV, press Select to show the controls and Select again to hide them. Move up for **…** or down for playback. Back closes menus. |
| Enter full screen | Choose **… → Focus**. Clicking the artwork leaves the Mac window size alone. Press Escape to exit full screen. |
| Keep Apple TV awake | **… → Advanced Settings → Keep TV awake** defaults to four hours after the last remote input. Choose **While open** for a longer installation. |
| Get around on Mac | ⌘1 opens the player, ⌘2 the shelf and ⌘F search. Choose **Listening → Mini Player** or press ⇧⌘M for the floating player. Space toggles playback in the player, including with controls hidden. |

## Lyrics on another screen

With lyrics enabled and a song playing, open **More (•••)**. The selected music service keeps control of audio. Both display options follow the current recording and its lyrics timing.

- **Picture in Picture** uses the system video window on Mac and iPhone. Choose **… → Mode → World** and then **… → Picture in Picture** for a miniature scene with synced lyrics. Mac keeps animating the scene when you minimize the gallery. On iPhone, start PiP before switching apps. In the background, a lightly moving still of the selected World accompanies the current and upcoming lines.
- **AirPlay on Mac** prepares a silent video of the lyrics. Once the AirPlay icon appears, select it and choose a screen from the macOS picker. Use the stop button beside the picker to end the stream. The Mac keeps a short queue of temporary video files while this runs. Allow for some delay at the receiver.
- **AirPlay on iPhone** uses [Screen Mirroring in Control Center](https://support.apple.com/en-us/102661). Keep Aksara open. When iOS 27 provides a separate presentation screen, the TV gets the lyrics and the phone keeps the controls. For ordinary screen mirroring, turn the phone sideways and choose **AirPlay → Show fullscreen**. Mirroring shares the phone screen, including anything you open next.

## What drives the scene

The catalog pairs **65 Worlds with 65 Gallery designs**. With **Match art to lyrics** on, the same Spotify track and timed lyrics select the same pair across Mac, iPhone and Apple TV. This includes Open Live Gallery on Mac without signing in. Aksara uses its bundled MiniLM model, the words and their timing. A late match can replace the opening scene. Artwork can tint the lighting, and compatible Macs and iPhones can use Apple Intelligence to refine the movement. Each screen works independently.

In World, the camera pulls out of the scene into the outgoing record. The two pressings cross, then the new scene opens through the grooves. The old record waits if the player takes time to confirm a skip. Reduce Motion keeps the quieter turntable. On Apple TV, the renderer adjusts scenery detail to the available GPU time and draws lyrics at the display resolution.

The renderer uses timed cues, pauses and repeated phrases. When a recording only has line timings, the movement within each line is an interpretation. Aksara does not listen through the microphone or measure the audio beat.

[![A contact sheet of all 65 World compositions with a single reference phrase](Docs/Images/worlds.jpg)](Docs/Images/worlds.jpg)

[Browse all 65 Gallery prints](Docs/Images/gallery.jpg) · [See how the newest pairs match song imagery](Docs/Development.md#matching-scenes)

## Returning to a saved release

The **`build-29`** tag marks the Spotify-only version with stable lyric spacing. **`build-27`** preserves the version before the 65-pair catalogue, native Mac video and record exchange. The earlier **`build-26`** tag is also available. To revisit a tag available in your clone without disturbing your current branch, run the following.

```sh
git fetch origin --tags
git worktree add --detach ../aksara-build-27 build-27
```

The new directory has no private configuration. Start with the simulator or [configure your own build](Docs/Setup.md). To develop from the snapshot, create a new branch inside that worktree. The [developer guide](Docs/Development.md) maps the player, shader passes, models and regression tests.

## Accounts, rights and privacy

The offline demo is the reproducible way to evaluate this project. The live integration is experimental. [Spotify’s developer policy](https://developer.spotify.com/policy) restricts combining Spotify content with external lyrics, synchronizing recordings with visual media and using Spotify content with AI models. This repository does not grant permission for those uses or include a distribution approval. Check the terms and obtain any required permissions before using the live integrations or distributing a build.

[Apple’s Developer Program License Agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) restricts synchronization of MusicKit content with other content. Leave `AKSARA_APPLE_MUSIC` off unless you have the necessary rights and permissions. A private build does not confer those rights.

Local IDs and signing settings belong in an ignored `.env` file. Spotify credentials stay in the device Keychain. MusicKit manages its own tokens. [Setup and data flow](Docs/Setup.md#what-leaves-the-device) · [Third-party materials](Docs/Development.md#bundled-materials)
