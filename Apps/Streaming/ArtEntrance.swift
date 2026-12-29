import AksaraKit
import SwiftUI

struct ArtInformation: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text("Aksara — Immersive Art for Music")
            .font(.system(.title2, design: .serif))
          Text(
            "In Gallery, the words set the rhythm. World places them inside a landscape. Midnight brings the light down for a darker room."
          )
          Text(
            "Enter the exhibition for eight silent works, or write a line of your own. On-device language analysis helps choose a scene, colours and movement for your words."
          )
        }
        Section("Privacy policy") {
          Text(
            "Now Playing follows song details and playback time from your player. Aksara never listens to your microphone or records system audio or your screen."
          )
          Text(
            "The exhibition draws live on this device. Your own line stays in memory during the session. Aksara doesn’t upload it or use it to train models. Leaving the exhibition clears the line. View preferences stay on this device."
          )
          Text(
            "When you connect Spotify, Aksara requests your library, playlists, playback status and devices so you can browse and control music. Spotify supplies the artwork and plays the audio. Aksara uses colours from the cover to light the scene."
          )
          #if os(macOS)
            Text(
              "Without a Spotify sign-in, Live Gallery uses macOS Automation to read the current song and playback time from the Spotify app. It can’t detect Spotify’s Private Session. Leave the gallery to stop reading."
            )
          #endif
          #if AKSARA_APPLE_MUSIC
            Text(
              "Apple Music access is optional. MusicKit handles authorization, browsing and playback. Revoke access in your device’s Media & Apple Music settings."
            )
          #endif
          Text(
            "For connected players, Show lyrics is on by default. Aksara sends the title, artist, album and duration to LRCLIB for synchronized lyrics. LRCLIB receives the request from your internet address. Song text can guide the art on this device. Turn off Show lyrics in Settings to stop connected player lookups."
          )
          Text(
            "Spotify authorization is stored in Keychain. Playlist pins, device choices and timing preferences stay on this device. Settings → Disconnect Spotify removes the local grant and Spotify preferences. You can also revoke access at spotify.com/account/apps."
          )
          #if os(iOS)
            Text(
              "The Drive widget shares the chosen preset and status locally. The widget has no access to the Spotify token."
            )
          #endif
          Text(
            "Spotify and LRCLIB handle requests under their own privacy policies. Disconnecting Aksara does not erase records held by those services."
          )
          Text(
            "Aksara has no advertising, third-party tracking or analytics."
          )
        }
        Section("Credits") {
          Text(
            "Original typography and environments rendered with Metal. Manrope and Instrument Serif are distributed under the SIL Open Font License. Language analysis uses Sentence Transformers all-MiniLM-L6-v2 under the Apache License 2.0."
          )
        }
        #if os(tvOS)
          Button("Done") { dismiss() }
        #endif
      }.formStyle(.grouped).navigationTitle("Privacy & credits")
        #if !os(tvOS)
          .toolbar { Button("Done") { dismiss() } }
        #endif
    }
    #if os(macOS)
      .frame(minWidth: 490, idealWidth: 560, minHeight: 420, idealHeight: 560)
    #endif
    .preferredColorScheme(.dark)
  }
}
