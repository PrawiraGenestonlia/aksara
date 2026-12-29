# Aksara — Immersive Art for Music

Release preparation · 1.0 (35) · 29 December 2026

**One Aksara, one future store listing.** AksaraTV, AksaraPhone and AksaraMac are the three platform builds. Each offers original works, personal text, a Spotify record shelf and playback with optional synchronized LRCLIB lyrics. The iPhone app includes Drive. Apple Music is off. The exhibition works before sign-in and remains accessible from the record shelf.

**Hold public distribution.** Resolve the [Spotify review questions](SpotifyReview.md), including authorization for visual synchronization and analysis, and document the applicable rights to display and process lyrics. The exhibition is one feature of the full app. Describe and test both paths in the build submitted to reviewers.

## The first minute

1. **0–10 seconds.** Let the balloons rise behind the invitation. Enter **First Light**. The first line moves into the sky.
2. **10–23 seconds.** Advance to **Tide Table**. Hide controls to let the letterforms share the screen with the kelp and fish.
3. **23–35 seconds.** Reveal controls. Compare World, Midnight and Gallery on the same work. Turn words off, then on.
4. **35–55 seconds.** Choose **Write a line**. Try “The last tram carries the rain home”. Choose **Create art**. A local language model and scene matcher help direct the piece. Show the real result, which can vary.
5. **55–60 seconds.** Leave the controls hidden and let the work continue. Use silence and original words for review footage. Do not include a third-party recording, lyrics, personal device name or real account.

The minute above demonstrates the exhibition. Also provide access and a rights-cleared walkthrough of Spotify connection, the record shelf, playback on a chosen device, optional lyrics and disconnect. [Store copy and reviewer instructions](AppStore.md) cover the whole app.

## Apple release checklist

- [ ] **Now Playing.** Verify automatic lyric lookup, the waiting state, seeking, pausing and changing tracks on a connected account. Test the Mac’s optional Spotify Automation request and denial, verify the two sandbox scripting groups and explain their use to review. Confirm the app includes no microphone, system audio capture or screen capture path. Document the local reader’s Private Session limitation.

- [ ] **Service access and licensing.** Resolve the integration and content rights questions above before submission. Confirm reviewer access on every platform. Keep the reviewed functionality and the distributed functionality identical.
- [ ] **One identity.** Confirm seller, name availability, team and a permanent explicit bundle ID. Register it and use [Add platforms](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/) to add iOS, tvOS and macOS to one App Store Connect record. Register the iPhone widget with the matching `.drive` suffix and check its Keychain access group. Validate icons, TV top shelf art and signing for every platform.
- [ ] **Archive configuration.** Keep `AKSARA_APP_ID` blank for current development installs. In a dedicated release configuration, set it to the full store ID and run `python3 Tools/configure.py --require-providers`. Verify the ID on all three archives, OAuth registration, provisioning and widget group. An ID change can create a new installation and leave existing local sign-in behind.

- [ ] **Privacy and support.** Publish the [policy draft](ArtPrivacy.md) and [support draft](ArtSupport.md) at stable public URLs. Add an actual monitored contact and identify the responsible publisher before publishing. Put the live policy link in the app alongside the policy text and in App Store Connect. Supply the tvOS policy text. Check all links while signed out. See [App privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) and [App Review §5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy).
- [ ] **Privacy verification.** Generate Xcode’s privacy report for each distribution archive. Compare the manifest with the final API usage, frameworks and actual network behavior on first launch, creating work and resuming. UserDefaults stores local preferences (CA92.1). System uptime measures elapsed animation time (35F9.1). Recheck [Apple’s required reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) when adding APIs. Include Mac Automation, Spotify, LRCLIB, artwork hosts, the widget, diagnostics and support processes in the assessment. Verify the service behavior and retention before choosing answers.
- [ ] **Rights.** Confirm authorship or distribution rights for all text, icons, imagery, shaders, fonts and model weights. Retain model and font notices. Verify distribution territories, age rating including darker scenes, export compliance, applicable business or trader status, rights declarations, pricing and agreements. Check [App Review §5.2](https://developer.apple.com/app-store/review/guidelines/#intellectual-property).
- [ ] **Physical devices.** Test cold launch with networking disabled, remote focus, large text, VoiceOver, Reduce Motion, rotation, foreground return, cancellation, rapid re-entry, long sessions on the oldest supported TV and display sleep after exit. Confirm system audio playing separately is undisturbed. Test the final signed builds on devices and through TestFlight before public review.
- [ ] **Store assets.** Capture final in-use images on each supported platform, including Mac. Use the correct build, avoid developer overlays and compare sizes with [Apple’s screenshot requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). Verify [metadata, completeness and functionality](https://developer.apple.com/app-store/review/guidelines/) under §§2.1, 2.3 and 4.2. Record accessibility labels only for features verified on each platform.
- [ ] **Distribution.** Archive AksaraTV, AksaraPhone and AksaraMac for generic device destinations using distribution signing. Validate each archive in Organizer, resolve warnings, provide review contact details and attach the instructions in [AppStore.md](AppStore.md). Check the app version and build selected on each platform before submission.

## Repeatable local checks

Run **Product → Test** with AksaraTV and AksaraPhone on their simulators. The [exhibition tests](../Tests/Art/ExhibitionTests.swift) verify the welcome screen and artwork in the same app as the player tests. Check Mac manually, including sign-in, shelf, exhibition and return to playback. Build the three Release apps with Apple Music off.

~~~sh
swift test --package-path Packages/AksaraKit
python3 -m unittest discover -s Tests/Tools
bash Tools/idle-test.sh
bash Tools/web-login-test.sh
python3 Tools/check-music-build.py --expect NO /path/to/AksaraMac.app /path/to/AksaraTV.app /path/to/AksaraPhone.app
~~~

The package check verifies MusicKit linkage and permission text, including embedded extensions. Verify the Spotify and LRCLIB settings separately and keep credentials out of captures. For an optional store video follow [Apple’s app preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/). The one-minute exhibition walkthrough is for internal review.

## Scope of permission

Apple’s [third-party services rule](https://developer.apple.com/app-store/review/guidelines/#intellectual-property) requires specific permission under the service’s terms, with evidence available on request. A listing such as [Dynamic Lyrics Widget: Lyrify](https://apps.apple.com/us/app/dynamic-lyrics-widget-lyrify/id6759321356) shows public features. It does not establish the developer’s licences, OAuth scopes, provider agreements or any approval for Aksara. Keep MusicKit off pending review of [Apple’s MusicKit conditions](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/).
