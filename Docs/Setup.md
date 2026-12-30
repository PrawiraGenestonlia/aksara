# Setup and listening guide

[Overview](../README.md) · [Developer guide](Development.md) · [Contributing](../CONTRIBUTING.md)

## First run on a Mac

Aksara uses Swift 6, SwiftUI, Metal, optional MusicKit and a local Swift package. Its deployment targets are macOS 15, iOS 18 and tvOS 18. The reference development machine used Apple silicon, Xcode 27.3 with the Metal Toolchain, Swift 6.4 and Python 3. Install the simulator runtimes for the platforms you want. No package service, model download or server setup is needed.

Run **AksaraTV**, **AksaraPhone** or **AksaraMac** from Xcode with no arguments. Choose **Enter exhibition** without signing in, or follow the Spotify instructions below to connect music. The [release checklist](Submission.md) covers one future App Store listing.

```sh
git clone https://github.com/PrawiraGenestonlia/aksara.git
cd aksara
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version
swift test --package-path Packages/AksaraKit
bash Tools/build.sh Mac Phone TV
```

You can also build just one target with `bash Tools/build.sh TV`. The script writes build products to `.artifacts/DerivedData` and logs to `.artifacts/`. The shared Xcode schemes are **AksaraMac**, **AksaraPhone** and **AksaraTV**. The phone target embeds **AksaraDrive**.

### Preview Velvet Theatre from Terminal

On a fresh clone, use an Apple TV simulator without a prior Aksara login. List the available simulators, then replace the example value with the identifier beside your Apple TV. Skip `boot` if it is already running.

```sh
xcrun simctl list devices available
TV_SIMULATOR_UDID="paste-your-tv-simulator-id-here"
xcrun simctl boot "$TV_SIMULATOR_UDID"
xcrun simctl bootstatus "$TV_SIMULATOR_UDID"
open -a Simulator
app=.artifacts/DerivedData/Build/Products/Debug-appletvsimulator/AksaraTV.app
xcrun simctl install "$TV_SIMULATOR_UDID" "$app"
xcrun simctl launch "$TV_SIMULATOR_UDID" local.aksara.tv \
  --proof --study-pair -studyPair 20 -roomMode World -readAlong NO --immersive
```

These commands use default bundle IDs. With a custom prefix, replace `local.aksara.tv` with the built app’s identifier. Stop the first run before switching previews.

```sh
xcrun simctl terminate "$TV_SIMULATOR_UDID" local.aksara.tv
xcrun simctl launch "$TV_SIMULATOR_UDID" local.aksara.tv --proof --preview-library --idle
```

![The Apple TV demo shelf with ten original record sleeves and a speaker picker](Images/record-shelf.png)

Choose a sleeve, open a record and try a sample speaker. No audio starts in this fixture. Remove the arguments for a normal launch. If the simulator stays on its Home Screen after a fast relaunch, stop the process in Xcode and run the scheme again.

## Local configuration

The simulator demo works with an empty configuration. Only configure live services where you have the applicable rights and permissions. See [the integration limits](../README.md#accounts-rights-and-privacy).

Create the private file once. The following leaves an existing `.env` intact.

```sh
test -f .env || cp .env.example .env
chmod 600 .env
```

Open `.env` locally and fill in the relevant lines. Use literal values with no quotes, `export`, inline comments or shell expressions. Never paste an OAuth client secret, password, access token, refresh token, signing key or GitHub credential here. A native app cannot keep values embedded in its bundle secret.

| Setting | Where it comes from |
| --- | --- |
| `AKSARA_SPOTIFY_CLIENT_ID` | Public 32-character client ID from your [Spotify developer dashboard](https://developer.spotify.com/dashboard). The app uses [authorization code with PKCE](https://developer.spotify.com/personal/documentation/web-api/concepts/authorization-code-pkce-flow). |
| `AKSARA_LRCLIB_APP_ID` | Public client-side application ID from the [LRCLIB developer portal](https://lrclib.net/developers). Keep any leading hyphen. |
| `AKSARA_APPLE_MUSIC` | Use `YES` to include Apple Music on Mac, iPhone and TV. A blank line, a missing value or `NO` leaves it out. |
| `DEVELOPMENT_TEAM` | Your 10-character Apple team ID for device signing. Keep certificates and private keys in Keychain. |
| `AKSARA_BUNDLE_PREFIX` | Development prefix. The default is `local.aksara`, with a platform suffix of `.phone`, `.mac` or `.tv`. Keep it unchanged for in-place updates. |
| `AKSARA_APP_ID` | Leave blank for existing development installs. For a future single store record, use its full explicit bundle ID across all three platforms. Drive adds `.drive`. Changing identity requires matching signing profiles and may require a fresh login. |

After editing the file, run the configuration command before building from Xcode.

```sh
python3 Tools/configure.py
open Aksara.xcodeproj
```

The build script runs the same command automatically. It accepts only the settings above and never executes the file as shell code. Environment variables override matching lines, including empty values. The generated `.artifacts/Local.xcconfig` is ignored and owner-readable. To clear cached settings, remove the relevant lines from `.env`, unset matching shell overrides, run the command again and rebuild. Existing installed apps retain their old IDs until replaced.

### Signing and provider settings

- All platforms use the same Spotify redirect URI, `local-aksara-phone-spotify://callback`, with no trailing slash. The word `phone` is intentional on Mac and TV too. Use a client registration that accepts this exact redirect. The scheme is independent of your Apple bundle prefix.
- The app requests `user-read-playback-state`, `user-modify-playback-state`, `playlist-read-private`, `playlist-read-collaborative` and `user-library-read` in one sign-in. Make sure the account can access your provider app. Spotify requires Premium for [starting and resuming playback](https://developer.spotify.com/personal/documentation/web-api/reference/start-a-users-playback).
- The prefix expands to `.mac`, `.tv`, `.phone` and `.phone.drive` targets. Use the same team for the iPhone app and widget. They share a display Keychain group under the same prefix. Keep your original prefix to update an existing installation in place.
- In Xcode, select the corresponding scheme, choose your paired device, check **Signing & Capabilities**, then run. For Apple TV pairing, open **Settings → Remotes and Devices → Remote App and Devices** on the TV and use Xcode’s device window on the same network. Keep device names, IDs and pairing codes out of commits.
- To create a local Mac package with both IDs configured, quit the local app and run `bash Tools/package.sh`. The script verifies signing and both identifiers before replacing `Build/Aksara.app`. It moves the local release product into place and keeps the previous installation compressed in `.artifacts/Previous.zip` to avoid duplicate Spotify callbacks. This is a local development package.

## Now Playing

Lyrics use the player’s song information and playback clock. Aksara does not use a microphone, system audio, a screen recording or a music recognition service. [Apple’s Now Playing framework](https://developer.apple.com/videos/play/wwdc2026/312/) lets apps publish information for Control Center. It does not provide a public feed of every other player’s current track. An unsupported player will not appear in Aksara.

1. **Connected playback** — Choose **Sign in to Spotify** on Mac or **Open Live Gallery** on iPhone and Apple TV. A new sign-in on Mac opens the library, where **Live Gallery** or **⌘L** returns to the artwork. When reopening with a song playing, Aksara uses the [account’s active playback](https://developer.spotify.com/documentation/web-api/reference/get-information-about-the-users-current-playback), even on another device. On iPhone and Apple TV, sign-in opens Live Gallery. Choose **… → Go to playlists** to browse, or **Open library** when idle. Use the waveform on the shelf to return to Live Gallery. Opening the viewer never starts playback or transfers it to a different speaker.
2. **Mac without a Spotify connection in Aksara** — Open the Spotify desktop app, then select **Open Live Gallery** in Aksara. Allow macOS Automation for Spotify. The system may call this permission “control”. Aksara only reads song details, playback state and position. If Spotify is closed you can choose **Open Spotify**. Opening Live Gallery alone never launches Spotify or controls playback. Move the pointer to reveal the controls. Choose **… → Focus** for full-screen art and press Escape to exit Focus. Press **⌘2** to leave Live Gallery. To connect an account, use **… → Advanced Settings → Sign in to Spotify**. The Spotify scripting interface does not expose the Private Session flag. Stop following before a private session.
3. The local Mac path needs the LRCLIB application ID for lyrics. It does not use a Spotify Web API client ID. To restore denied access, allow Spotify under Aksara in **System Settings → Privacy & Security → Automation**, then choose **Try again** in the viewer.
4. Aksara uses the player’s position even when you join mid-song. A new timed match follows pauses, skips and seeks as the player reports them. Read-only playback stays under the original player’s control. If the exact result lacks timing, Aksara searches LRCLIB by title and artist. A close duration and matching credits help it distinguish releases. Choose **… → Lyrics → Find lyrics** when the match is uncertain.
5. To compare two displays, enable **Show lyrics** and **Match art to lyrics** on both. Play the same Spotify track, choose **World** and wait for the timed lyrics. The scene names should agree. Different recordings, a missing match or a manual lyric selection can change the result. Album art can tint the lighting on a signed-in device.

## Apple Music

**The default build excludes Apple Music.** The setting applies to all three apps at compile time. To include it, review the [integration limits](../README.md#accounts-rights-and-privacy), set `AKSARA_APPLE_MUSIC=YES` in your local `.env` and run `python3 Tools/configure.py` before rebuilding. Set `AKSARA_LRCLIB_APP_ID` for live lyric lookup. The silent simulator preview needs no provider IDs.

1. For a personal build, sign each target with your team. In [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list), select each explicit App ID and enable **App Services → MusicKit**. Save the change. The defaults are `local.aksara.mac`, `local.aksara.phone` and `local.aksara.tv`. Use your actual prefix if you changed it. The Drive widget stays on Spotify. [Apple’s automatic token setup](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api) requires no private key or Apple Music token in the project.
2. Sign in to Music on the device. Choose **Use Apple Music** on the welcome screen or under **Settings → Music source**. Allow the system permission when prompted. If access was declined, enable Aksara under **Privacy & Security → Media & Apple Music** in the device settings and try again.
3. The shelves start with your library. Select **Playlists**, **Albums** or **Songs**, then **Find → Apple Music** to search that part of the catalog. Select a track or play a whole album or playlist. Catalog playback requires an eligible subscription. Availability of purchased or synced files depends on the local Music library.
4. iPhone and Apple TV follow the local system Music player. Mac uses a separate in-app queue, so start playback from Aksara’s shelf. Apple Music does not follow another device’s queue.
5. **Show lyrics** starts on for Apple Music. The selected song’s details go to LRCLIB. Use the named view button to cycle through **Gallery**, **World** and **Midnight**. Choose **Lyrics** for **Sing along**, timing or **Wrong lyrics?**. **More** offers additional controls, including display options on Mac and iPhone.
6. Turn off **Settings → Show lyrics** to stop lyric lookups for this service. Choose **Settings → Music source → Use Spotify** to return. If Spotify has no saved login, choose **Choose another source**. Leaving Apple Music pauses the in-app Mac queue. The iPhone and Apple TV system player can keep running independently.

If the catalog fails after consent, verify that the exact signed bundle ID has MusicKit enabled for the same developer team, then retry. Device permission and the developer service are separate checks. You can exercise the interface without an account in the Debug simulator with `--proof --apple-proof`.

### Disable Apple Music everywhere

1. Set `AKSARA_APPLE_MUSIC=NO` in `.env`. Remove any shell or Xcode override for that variable.
2. Run `python3 Tools/configure.py`, then rebuild and reinstall **AksaraMac**, **AksaraPhone** and **AksaraTV**. Editing the file alone leaves installed apps unchanged.
3. Open each updated app. It clears any saved service selection and uses Spotify. The Apple Music player, permission request and service picker are absent. The build setting leaves App Services and existing device permissions unchanged.

## Spotify controls

1. Choose **Sign in to Spotify** on Mac or **Open Live Gallery** on iPhone and Apple TV. On TV follow the sign-in prompt with a nearby phone or tablet. If the Mac or iPhone sign-in sheet closes early, use the browser option below the error. **Update Spotify access** upgrades an older sign-in missing library or control scopes.
2. **Show lyrics** is on by default. Aksara remembers an explicit choice to disable it for the player. A track can play on another speaker. Open **… → Playing on** to see the current output or choose a starting speaker for future playback.
3. Pick an album, playlist or song. The shelf and track lists load more as you scroll. Search also checks later pages. With no active session, choose a speaker. If none appear, open Spotify on the intended device and refresh. A paused player can be resumed from the shelf.
4. On TV, Focus normally opens automatically. Press Select once on the artwork to reveal controls and again to hide them. Use Up to reach **…** and Down for playback. Select activates the highlighted button. Use Back to close a panel or to return to the shelf. On Mac, click the artwork to toggle controls without resizing the window. Only **… → Focus** requests full screen.
5. Choose **… → Lyrics**. If a line consistently arrives early or late, use **Earlier** or **Later**. For a different recording select **Choose another recording…**. Some results have only plain text or no lyrics. Private sessions, local files, podcasts and ads are excluded.

### Keep Apple TV awake

By default, Aksara keeps the screen awake for four hours from opening the app or using the remote. This includes the home screen, record shelf, settings, paused artwork and playback on another speaker. Automatic track changes leave the timer alone.

Choose **… → Advanced Settings → Keep TV awake** to change the interval, use **While open** for an unlimited session, or select **System default** to follow your normal Apple TV settings. Leaving Aksara or reaching the time limit returns control to tvOS. Aksara never quits the app or stops your music when the timer ends. The TV panel may have its own screen protection.

### Drive on iPhone

Set up **Settings → CarPlay** while parked. Choose a favorite or keep **Controls only**. Add the **Drive** widget to a supported vehicle’s widget stack from iPhone Settings, or use the **Start Drive** shortcut. Drive offers playback controls without a standalone CarPlay launcher or animated lyrics. Its optional locked access is off by default.

## What leaves the device

The optional Mac Automation connection reads song metadata from the running Spotify app locally. The same LRCLIB lookup described below applies. Aksara captures no system audio, microphone input or screen content.

When included, MusicKit handles Apple Music authorization, library requests, catalog searches, artwork and playback with Apple. Aksara stores the chosen service, lyric preferences and pinned playlist IDs locally. The music services keep separate playback sessions.

Spotify receives sign-in, playback, library, artwork and transport requests. Refresh credentials are stored in the device Keychain. Aksara does not require a shared account service. Use **Disconnect Spotify** to remove that local grant.

With lyrics on for either service, LRCLIB receives the song title, artist, album when present and duration, plus the public LRCLIB application ID. Lookup requests exclude service track IDs, account tokens and audio. Lookup results stay in memory. The device handles text analysis, layout and rendering. The widget shares display information with the phone app. Keep build logs, diagnostic captures and recordings of real sessions private.
