# Aksara

A lyrics viewer for the living room, built with SwiftUI and Metal for **Apple TV, Mac and iPhone**. Words move through a scene as the singer phrases a line. A returning chorus can arrive in a heavier face. During an instrumental, the light keeps moving and the room stays on screen.

![Velvet Theatre on Apple TV. The words “Carry the light” hang above a grand piano and reflect across the floorboards.](Docs/Images/velvet-theatre.jpg)

**Build 26** · [Try the simulator](#try-it-without-an-account) · [Set up a device](Docs/Setup.md) · [Find your way around the code](Docs/Development.md) · [Contribute](CONTRIBUTING.md)

## Try it without an account

Start here if you just want to see it move. The demo uses original text and a simulated song clock. It runs silently without Spotify, LRCLIB, Apple Intelligence or a backend.

1. On an Apple silicon Mac, install Xcode with the Metal Toolchain and a tvOS or iOS simulator runtime. Build 26 was tested with Xcode 27.3. The command-line tools also use Python 3.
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

For the record shelf, replace the arguments with `--proof`, `--preview-library` and `--idle`. Stop the app between runs. Disable demo arguments before using your own account. The demo switches are simulator-only in normal Debug builds. [Terminal walkthrough and device setup](Docs/Setup.md).

## Using Aksara

The three apps work independently. A TV can display a track playing on a different speaker while the Mac stays off. Each installation signs in separately, follows the active Spotify Connect player for that account and draws the lyrics locally. Spotify plays the audio. The optional lyrics lookup uses LRCLIB.

| To do this | Use |
| --- | --- |
| Start music | Open a playlist or album sleeve and choose a track. From idle, use **Choose speaker** if prompted. Open Spotify on the intended player and refresh if it is missing. |
| Change the view | Press the named mode in the bottom bar. **Gallery** animates the type, **World** puts it in a setting and **Midnight** lowers the light. |
| Read along | Choose **Lyrics → Sing along**. Return with **Show art**. On Mac and iPhone you can also tap a line to seek. |
| Correct a mismatch | Use **Lyrics → Wrong lyrics?** for another recording. **Earlier** and **Later** adjust by 0.1 seconds for the current song and output. |
| Clear the screen | Choose **Hide controls**. On TV use Select to reveal them and Back again to browse. On Mac or iPhone tap or click the stage. |
| Get around on Mac | ⌘1 opens the player, ⌘2 the shelf, ⌘F search and ⇧⌘M the mini player. |

## What drives the scene

The catalog pairs **60 Worlds with 54 Gallery designs**. A track keeps its pair when the viewer switches modes. A local MiniLM model, language cues, cover colors and phrase timing guide the selection. Compatible iPhones and Macs can also use Apple Intelligence. Apple TV runs its own local analysis.

The renderer uses timed cues, pauses and repeated phrases. When a recording only has line timings, the movement within each line is an interpretation. Aksara does not listen through the microphone or measure the audio beat.

[![A contact sheet of all 60 World compositions with a single reference phrase](Docs/Images/worlds.jpg)](Docs/Images/worlds.jpg)

## Returning to this version

The annotated Git tag **`build-26`** marks this version. To revisit it without disturbing work on your current branch, run the following from your clone.

```sh
git fetch origin --tags
git worktree add --detach ../aksara-build-26 build-26
```

The new directory has no private configuration. Start with the simulator or [configure your own build](Docs/Setup.md). To develop from the snapshot, create a new branch inside that worktree. The [developer guide](Docs/Development.md) maps the player, shader passes, models and regression tests.

## Accounts, rights and privacy

The offline demo is the reproducible way to evaluate this project. The live integration is experimental. [Spotify’s developer policy](https://developer.spotify.com/policy) restricts combining Spotify content with external lyrics, synchronizing recordings with visual media and using Spotify content with AI models. This repository does not grant permission for those uses or include a distribution approval. Check the terms and obtain any required permissions before using the live integrations or distributing a build.

Local IDs and signing settings belong in an ignored `.env` file. Credentials stay in the device Keychain. [Setup and data flow](Docs/Setup.md#what-leaves-the-device) · [Third-party materials](Docs/Development.md#bundled-materials)
