# Spotify review preparation

**Internal working document · 28 December 2026.** Aksara is one app. A visitor can enter the exhibition before signing in. The Spotify features below are present in the same build. No request has been sent and no permission is implied.

## Proposed introduction for a policy or partnership discussion

**Aksara — Immersive Art for Music**

Aksara turns a living room into a changing art installation. Words rise through a field of balloons, drift through a kelp forest or take the place of the landscape itself. Light, motion and typography are rendered on the viewer’s device.

The exhibition in Aksara is fully usable without an account. Visitors can watch eight original works, remove the words entirely or write their own line and see how local language analysis shapes the scene.

We would like to discuss permission to connect Aksara to Spotify for home listening on Apple TV, iPhone and Mac. Our prototype can follow the listener’s active Spotify device, browse their library and send playback commands. Spotify plays the recording. Aksara uses playback position to time animated visuals and, when enabled, synchronized lyrics obtained from LRCLIB. It sends track details directly to that service for matching. We do not capture, store or redistribute Spotify audio.

We recognize that this proposal involves external content and synchronization with visual media. Our prototype also samples artwork colours, uses track information in scene selection and offers an iPhone voice shortcut. We seek written guidance on whether any of these uses can be authorized, including the applicable agreement, devices, attribution, monetization and rights evidence. We can narrow the request to a permitted scope and remove other features before distribution.

## Decision to request

Ask whether Spotify will consider the synchronized experience at all before investing in broad API access. Specify the difference between **timed visuals alone**, **timed visuals with independently licensed lyrics** and **an independent exhibition with no playback clock**. Ask for written authorization to cover each requested use, platform, territory and business model, or a clear scope for redesign. Do not tick a compliance declaration for features that still conflict with policy.

## What the prototype actually does

| Step | Data and behavior |
| --- | --- |
| Authorize | Each installation obtains its own authorization with the app’s public client ID, OAuth authorization code and PKCE. The refresh grant is stored in Keychain. There is no client secret in the app. |
| Browse and control | The app requests playlists, saved albums and songs, artwork, active playback position and available players. It can start or control playback on a selected Spotify device. Aksara does not host the audio. The iPhone prototype also offers Drive controls and a Siri shortcut. |
| Match words | With lyrics enabled, a direct HTTPS request sends title, artist, album when present and duration to LRCLIB. Manual alternatives use title and artist. Requests include the LRCLIB application identity. The recipient sees the network address. Spotify credentials, track IDs and audio are absent from these requests. |
| Choose visuals | Track identity and title can influence the choice. Code samples the cover palette. LRCLIB text can be processed by local rules, Natural Language and MiniLM, with optional on-device Foundation Models refinement on supported hardware. An independent exhibition uses original or user-supplied words. No audio model is involved. |
| Display | The Spotify clock can drive Gallery, Midnight, World and line-by-line reading, including when audio plays on another device. The prototype supports additional visual output on supported devices. Include projection and Picture in Picture in the request. |
| Disconnect | Settings → Disconnect Spotify removes the grant, player preference, pins, cached timing preferences and Drive preset on that device. Verify failed Keychain deletion, in-flight requests, cached covers, lyric responses and other linked installations. Users can revoke access at [Spotify account apps](https://www.spotify.com/account/apps/). |

### Requested scopes in the current sign-in

| Scope | Prototype use | Minimum-access decision |
| --- | --- | --- |
| `user-read-playback-state` | Active recording, elapsed time, playing state and available outputs | Even this read-only request needs clearance for the proposed use of timing. |
| `user-modify-playback-state` | Play, pause, seek, skip, repeat, shuffle and start on a selected output | Remove if all remote controls are dropped. |
| `playlist-read-private` | Browse private playlists | Remove with the playlist shelf. |
| `playlist-read-collaborative` | Include collaborative playlists | Remove if collaborative playlists are out of scope. |
| `user-library-read` | Saved songs and albums | Remove with library browsing. |

The current client requires all five in one grant. A narrower application requires changing scope validation, endpoints and UI together. No user needs to create a developer application for a properly approved public integration.

## Review risks and evidence

Check the [Spotify Developer Policy](https://developer.spotify.com/policy), [Developer Terms](https://developer.spotify.com/terms) and [Design and Branding Guidelines](https://developer.spotify.com/personal/documentation/design) against the final build.

| Issue | Required resolution |
| --- | --- |
| External content and timed visuals, III.5–6 | **Blocking.** Combining Spotify playback with external words and timing visual art to recordings are separate issues. Removing the words leaves the visual synchronization question. Obtain explicit authorization or remove the covered behaviors. |
| Track information sent to LRCLIB, III.9 | Confirm whether any permitted transfer applies. The current automatic lookup sends metadata to a different service. Turning off a preference by default would leave the feature in the product. |
| Analysis and models, III.13–14 | Treat analysing the cover or title as a separate risk. Isolate Spotify data from analysis and model inputs unless expressly permitted. Trace identifiers, prompts, scene ranking and derived values. Local execution alone does not resolve these restrictions. Secure rights for processing third-party text separately. |
| Voice control, III.3 | Exclude the Siri playback shortcut from a proposed standard integration. Review widget intents, remote interactions and car use explicitly. The iPhone app ships with the Drive widget. |
| Attribution and covers, II.4–5 | Provide official attribution, item links and unmodified artwork where required. Review each shelf, animated sleeve, player, mini player and fullscreen output. The current clean fullscreen design hides attribution. Resolve that conflict before applying. |
| Core player, III.11 | Show the unique artwork and independent creation flow first. Justify each library and transport feature. Consider removing the duplicate player and library. A clear creative purpose does not waive other requirements. |
| Devices and business model | The Terms include controlling a background Spotify app within Streaming. Confirm TV eligibility explicitly under Approved Devices. Check Premium eligibility and §IV before proposing payments, advertising or charging for access. Never assume a separate speaker removes Streaming obligations. |
| User data, I.2 | Demonstrate disconnect, revocation, deletion and cessation of processing within the policy’s five-day limit across devices, caches and credentials. Publish a privacy policy for the entire app naming each recipient and explain controls before authorization. |
| Lyrics and other rights | Obtain evidence covering reproduction, synchronized display, animation, language analysis, projection, commercial use and relevant territories. A [LRCLIB application registration](https://lrclib.net/developers) identifies a client. No corresponding grant of those rights was found in this project. |

## Application file to assemble

1. Confirm eligibility for [Spotify Business](https://developer.spotify.com/business). Spotify describes a registered business or organization with a public product. Its [December API update](https://developer.spotify.com/personal/documentation/web-api/references/changes/december-2026) removed the 250,000 monthly-user threshold. Business verification and integration review remain. The Personal registration shown during development does not demonstrate public access.
2. Prepare the legal business name, authorized representative, public product page, support and privacy URLs, client registration, platform identifiers, exact redirect URI and proposed markets. Keep credentials and personal documents out of this repository.
3. Obtain written policy guidance and applicable licences. Prepare a per-feature list of what will ship. Match OAuth scopes and redirect registration to the final implementation. Avoid asking each user for a client ID or splitting one integration across multiple apps to evade limits.
4. Provide an accurate review recording. The silent exhibition proves independent value. A connected review also needs a separate, authorized walkthrough covering consent, library use, active device, synchronization, attribution, data flow and disconnect. Use rights-cleared demonstration material and identify any simulated playback.
5. Only submit the scope covered by permissions. For Apple review, have written evidence available under [App Review §5.2.2](https://developer.apple.com/app-store/review/guidelines/#intellectual-property), update privacy declarations and give reviewers full access as required by §2.1.

### Engineering references

- [Authorization and scopes](../Packages/AksaraKit/Sources/AksaraServices/SessionStatus.swift), [session and deletion](../Apps/Streaming/SpotifySession.swift), [lyrics requests](../Packages/AksaraKit/Sources/AksaraServices/LyricsLibrary.swift)
- [Scene selection](../Apps/Shared/Direction.swift), [cover sampling](../Apps/Streaming/CoverDirection.swift), [language analysis](../Apps/Streaming/LocalDirection.swift), [playback timing](../Apps/Streaming/NowPlaying.swift)
- [Drive shortcut](../Apps/Drive/DriveShortcut.swift), [shared display state](../Apps/Drive/DriveControls.swift), [visual output](../Apps/Streaming/StageOutput.swift)
