import AksaraKit
import SwiftUI

/// The first frame is a live view of the first work, on the same renderer as the exhibition.
struct ArtEntrance<Actions: View>: View {
  let enter: () -> Void
  @ViewBuilder let actions: () -> Actions
  @State private var information = false
  @State private var start = uptime()
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.scenePhase) private var phase
  @AppStorage("still") private var still = false
  @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17

  private var introduction: String {
    "Explore eight original works, or connect your music for moving scenes and synced lyrics from LRCLIB."
  }

  private func canvas(wide: Bool) -> some View {
    ZStack {
      TimelineView(
        .animation(
          minimumInterval: 1 / 24.0, paused: reduce || still || information || phase != .active)
      ) { _ in
        Stage(
          score: Score.instrumental, time: 9_000_000 + max(0, uptime() - start),
          still: still || reduce, design: StageDesign(pair: ScenePair.all[54]),
          overrideMode: .world)
      }
      LinearGradient(
        stops: [
          .init(color: paper.opacity(wide ? 0.96 : 0.99), location: 0),
          .init(color: paper.opacity(wide ? 0.76 : 0.92), location: wide ? 0.29 : 0.31),
          .init(color: paper.opacity(0.14), location: wide ? 0.73 : 0.81),
          .init(color: .clear, location: 1),
        ], startPoint: wide ? .leading : .bottom, endPoint: wide ? .trailing : .top)
    }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
  }

  private func invitation(_ size: CGSize, wide: Bool) -> some View {
    let short = wide && size.height < 455
    let tight = short || size.height < 650
    let inset: CGFloat = wide ? size.width * 0.074 : max(23, size.width * 0.071)
    let width = wide ? min(size.width * 0.52, television ? 910 : 630) : size.width - inset * 2
    let display = min(width / 5.95, size.height * (short ? 0.154 : 0.106))
    let mark: CGFloat = television ? 58 : short ? 28 : 40
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: television ? 17 : 11) {
        AksaraMark().frame(width: mark, height: mark)
        Text("Aksara").font(displayFace(mark * 0.64, 570)).tracking(-mark * 0.022)
      }.accessibilityElement(children: .combine)
      Spacer(minLength: short ? 12 : tight ? 18 : 32).frame(
        maxHeight: wide ? size.height * 0.083 : 48)
      VStack(alignment: .leading, spacing: -display * 0.115) {
        Text("Immersive Art")
        HStack(alignment: .firstTextBaseline, spacing: display * 0.195) {
          Text("for")
          Text("Music").italic().foregroundStyle(Color(red: 1, green: 0.82, blue: 0.65))
        }
      }.font(.system(size: display, weight: .regular, design: .serif))
        .tracking(-display * 0.023).lineLimit(1).minimumScaleFactor(0.66)
        .accessibilityElement(children: .ignore).accessibilityLabel("Immersive Art for Music")
        .accessibilityAddTraits(.isHeader)
      if !short {
        Text(introduction)
          .font(television ? .system(size: 32) : .system(size: min(25, bodySize)))
          .lineSpacing(television ? 6 : 3).foregroundStyle(ink.opacity(0.88))
          .frame(maxWidth: television ? 715 : 370, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true).padding(.top, tight ? 12 : 22)
      }
      VStack(alignment: .leading, spacing: television ? 16 : short ? 3 : 8) {
        Button(action: enter) {
          HStack(spacing: television ? 28 : 16) {
            Text("Enter exhibition")
            Image(systemName: "arrow.right").fontWeight(.medium)
          }.font(television ? .system(size: 34, weight: .semibold) : .headline)
            .padding(.horizontal, television ? 0 : 10).frame(minHeight: television ? 52 : 44)
        }.primaryActionStyle().accessibilityHint("Eight original works. No sign-in needed.")
        actions()
        Button {
          information = true
        } label: {
          Text("Privacy & credits").font(television ? .system(size: 26) : .subheadline)
            .frame(minHeight: 44).padding(.horizontal, television ? 0 : 4)
        }.tabStyle().opacity(0.89)
      }.padding(.top, short ? 12 : television ? 55 : tight ? 20 : 31)
    }.frame(width: width, alignment: .leading)
      .padding(.leading, inset).padding(.vertical, short ? 8 : television ? 44 : 22)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    GeometryReader { geo in
      let size = geo.size
      let wide = size.width > size.height
      ZStack(alignment: wide ? .leading : .bottomLeading) {
        canvas(wide: wide)
        if wide && size.height > 480 {
          VStack(alignment: .trailing, spacing: television ? 10 : 6) {
            Text("First Light").font(.system(size: television ? 42 : 24, design: .serif).italic())
            Text("01  /  08").font(displayFace(television ? 23 : 13, 560)).monospacedDigit()
          }.shadow(color: .black.opacity(0.9), radius: 8, y: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, size.width * 0.055).padding(.bottom, size.height * 0.062)
            .accessibilityHidden(true)
        }
        ViewThatFits(in: .vertical) {
          invitation(size, wide: wide)
          ScrollView { invitation(size, wide: wide) }
        }
      }.frame(width: size.width, height: size.height)
    }
    .background(paper.ignoresSafeArea()).preferredColorScheme(.dark).foregroundStyle(ink).tint(ink)
    .sheet(isPresented: $information) { ArtInformation() }
    .task { await LetterView.prepare() }
  }
}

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
            "The exhibition draws live on this device. Your own line stays in memory during the session. Aksara doesn’t upload it or use it to train models. Leaving the exhibition clears the line. View preferences stay on this device."
          )
          Text(
            "When you connect Spotify, Aksara requests your library, playlists, playback status and devices so you can browse and control music. Spotify supplies the artwork and plays the audio. Aksara uses colours from the cover to light the scene."
          )
          #if AKSARA_APPLE_MUSIC
            Text(
              "Apple Music access is optional. MusicKit handles authorization, browsing and playback. Revoke access in your device’s Media & Apple Music settings."
            )
          #endif
          Text(
            "When Show lyrics is on, Aksara sends the title, artist, album and duration to LRCLIB for synchronized lyrics. LRCLIB receives the request from your internet address. Song text can guide the art on this device. Turn off Show lyrics in Settings to stop lookups."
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
