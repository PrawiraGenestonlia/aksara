import AksaraKit
import SwiftUI

struct PhoneHome: View {
  @Environment(\.scenePhase) private var phase
  @State private var spotify = SpotifySession()
  @State private var studies = PhoneStudies()
  @State private var receiver = Receiver()
  @State private var setup = false
  @State private var mac = false
  @State private var client = ""
  @State private var developerSettings = false
  @State private var collapsed = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("syncOffset") private var offset = 0.0
  @AppStorage("larger") private var larger = false
  @AppStorage("still") private var still = false

  var body: some View {
    ZStack {
      paper.ignoresSafeArea()
      if mac {
        CompanionView(receiver: receiver)
          .overlay(alignment: .bottomTrailing) {
            Button {
              receiver.disconnect()
              mac = false
            } label: {
              Image(systemName: "xmark.circle.fill").font(.title2).padding()
            }.accessibilityLabel("Leave Mac display")
          }
      } else if studies.active || (spotify.track != nil && !collapsed) {
        NowLyrics(spotify: spotify, studies: studies, settings: { setup = true }) {
          if studies.active { studies.stop() }
          collapsed = true
        }
        .transition(still || reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
      } else {
        library
      }
    }
    .animation(
      reduce || still ? nil : .spring(duration: 0.42, bounce: 0.10),
      value: studies.active || (spotify.track != nil && !collapsed)
    )
    .alert(
      "Playback",
      isPresented: Binding(
        get: { spotify.feedback != nil }, set: { if !$0 { spotify.feedback = nil } })
    ) {
      Button("OK") { spotify.feedback = nil }
    } message: {
      Text(spotify.feedback ?? "")
    }
    .foregroundStyle(ink).tint(ink).preferredColorScheme(.dark)
    .sheet(isPresented: $setup) { settings }
    .onOpenURL { spotify.receive($0) }
    .onChange(of: spotify.connected) {
      if spotify.connected {
        setup = false
        collapsed = false
      }
    }
    .onChange(of: spotify.canControl) { if spotify.canControl { setup = false } }
    .onChange(of: phase, initial: true) { _, value in
      if value == .background {
        receiver.disconnect()
        studies.stop()
      }
      if value == .active {
        #if DEBUG
          #if targetEnvironment(simulator)
            if CommandLine.arguments.contains("--test-lyrics") { spotify.previewLyrics() }
          #endif
          if CommandLine.arguments.contains("--show-sign-in") { setup = true }
          if CommandLine.arguments.contains("--silent-study") {
            mac = true
            receiver.study()
          }
          if CommandLine.arguments.contains("--muted-phone-test") { studies.start(muted: true) }
        #endif
        if mac && !receiver.connected && receiver.preview == nil { receiver.restore() }
      }
      refresh()
    }
    .onChange(of: mac) { refresh() }
    .onChange(of: studies.active) {
      if !studies.active { collapsed = true }
      refresh()
    }
  }

  private func refresh() {
    spotify.setActive(phase == .active && !mac && !studies.active)
  }

  private var library: some View {
    GeometryReader { box in
      let width = min(box.size.width, 560)
      let hero = max(310, min(500, box.size.height * 0.52))
      ScrollView {
        VStack(spacing: 0) {
          ZStack(alignment: .top) {
            HorizonPrint(index: 0, wide: true)
              .frame(height: hero + box.safeAreaInsets.top)
              .mask(
                LinearGradient(
                  stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                  startPoint: .top, endPoint: .bottom)
              )
              .offset(y: -box.safeAreaInsets.top)
            Text("Aksara").font(.custom("CormorantGaramond-Regular", size: min(width * 0.19, 78)))
              .tracking(-3)
              .shadow(color: .black.opacity(0.32), radius: 8).padding(.top, 8)
            HStack {
              Button {
                mac = true
                receiver.restore()
              } label: {
                Image(systemName: "desktopcomputer").glassIcon()
              }
              .accessibilityLabel("Use as Mac display")
              Spacer()
              Button {
                setup = true
              } label: {
                Image(systemName: "slider.horizontal.3").glassIcon()
              }
              .accessibilityLabel("Settings")
            }.padding(.horizontal, 20).padding(.top, 6)
          }.frame(height: hero, alignment: .top)
          VStack(spacing: 12) {
            if let track = spotify.track {
              Button {
                collapsed = false
              } label: {
                HStack(spacing: 14) {
                  Image(systemName: "waveform").font(.title2)
                  VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: track.song.title).font(.headline)
                    Text(verbatim: track.artists).font(.subheadline).opacity(0.7)
                  }.lineLimit(1)
                  Spacer()
                  Image(systemName: "chevron.up")
                }.padding(18).crystal(RoundedRectangle(cornerRadius: 25))
              }
            } else if spotify.connected {
              Text(spotify.message).font(.subheadline).opacity(0.82)
              Link(destination: URL(string: "https://open.spotify.com/")!) {
                sourceLabel("Open Spotify", "arrow.up.right")
              }
            } else {
              Button {
                setup = true
              } label: {
                sourceLabel("Connect Spotify", "headphones")
              }
              Text("Play a song in Spotify, then follow the lyrics here.")
                .font(.footnote).foregroundStyle(ink.opacity(0.7)).multilineTextAlignment(.center)
            }
            HStack {
              Text("Studio sessions").font(.title2.bold()).tracking(-0.5)
              Spacer()
              Button {
                studies.start()
              } label: {
                Label("Play all", systemImage: "play.fill").font(.subheadline.weight(.semibold))
                  .frame(minHeight: 44)
              }
            }.padding(.top, 14)
            HStack(alignment: .top, spacing: 13) {
              ForEach(0..<3, id: \.self) { index in
                Button {
                  studies.start(at: index)
                } label: {
                  VStack(alignment: .leading, spacing: 6) {
                    HorizonPrint(index: index).aspectRatio(1, contentMode: .fit)
                      .clipShape(RoundedRectangle(cornerRadius: 16))
                      .overlay(
                        RoundedRectangle(cornerRadius: 16).stroke(
                          .white.opacity(0.12), lineWidth: 0.7)
                      )
                      .padding(.bottom, 4)
                    Text(["After Rain", "Paper Birds", "Senja"][index]).font(.subheadline.bold())
                      .lineLimit(1).minimumScaleFactor(0.67)
                    Text(["0:40", "0:24", "0:26"][index]).font(.caption.monospacedDigit()).opacity(
                      0.65)
                  }.frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            }
            if !studies.message.isEmpty { Text(studies.message).font(.footnote) }
          }.frame(maxWidth: width - 46).padding(.bottom, 26)
        }
      }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
        .scrollClipDisabled()
    }.background(Color(white: 0.038).ignoresSafeArea()).buttonStyle(TouchDown())
  }

  private func sourceLabel(_ title: String, _ icon: String) -> some View {
    Label(title, systemImage: icon).font(.headline).foregroundStyle(paper)
      .frame(maxWidth: .infinity, minHeight: 56).background(ink, in: Capsule())
  }

  private var settings: some View {
    NavigationStack {
      Form {
        Section("Spotify") {
          Text(spotify.message)
          if spotify.connected {
            if !spotify.canControl {
              if let error = spotify.loginError {
                Text(error).font(.footnote).foregroundStyle(.orange)
              }
              if spotify.busy {
                ProgressView()
                if spotify.canCancel { Button("Cancel") { spotify.endLogin() } }
              } else {
                Button("Enable controls") { spotify.connect(spotify.savedClient) }
                Button("Enable through browser") {
                  spotify.connect(spotify.savedClient, browser: true)
                }
              }
              Text(
                "Approve playback control once to pause, skip and seek on your active Spotify device. Requires Premium."
              ).font(.footnote)
            }
            Toggle(
              "Show synced lyrics",
              isOn: Binding(get: { spotify.lyricsEnabled }, set: { spotify.enableLyrics($0) }))
            Button("Disconnect Spotify", role: .destructive) {
              spotify.disconnect()
              client = ""
            }
          } else {
            if spotify.busy {
              ProgressView()
              if spotify.canCancel { Button("Stop sign-in") { spotify.endLogin() } }
            } else {
              Button("Sign in with Spotify") { spotify.connect(client) }
                .disabled(SessionLogin(client: client) == nil)
              Button("Sign in through browser") { spotify.connect(client, browser: true) }
                .disabled(SessionLogin(client: client) == nil)
            }
            DisclosureGroup("Developer settings", isExpanded: $developerSettings) {
              TextField("Public Client ID", text: $client)
                .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(spotify.busy)
              if SessionLogin(client: client) == nil {
                Text("Enter the 32-character public Client ID.")
              }
              Text("Registered redirect URI").font(.caption)
              Text(SessionLogin.redirect).font(.footnote.monospaced()).textSelection(.enabled)
              Button("Copy redirect URI") { UIPasteboard.general.string = SessionLogin.redirect }
              Link(
                "Spotify Developer Dashboard",
                destination: URL(string: "https://developer.spotify.com/dashboard")!)
            }
          }
          Text(
            "Follows the active device on your account, which may be another phone. When enabled, Aksara sends song details to LRCLIB while Aksara is open. Audio stays in Spotify."
          ).font(.footnote).foregroundStyle(.secondary)
        }
        LightStudio()
        Section("Lyrics display") {
          LabeledContent("Lyric delay", value: "\(Int(offset)) ms")
          Slider(value: $offset, in: -2500...2500, step: 50).accessibilityLabel(
            "Lyric delay in milliseconds")
          if offset != 0 { Button("Reset timing") { offset = 0 } }
          Toggle("Larger type", isOn: $larger)
          Toggle("Reduce motion", isOn: $still)
          Text(
            "The three bundled pieces play on this iPhone. Playback stops when Aksara goes into the background."
          ).font(.footnote)
        }
      }
      .scrollContentBackground(.hidden)
      .background(RoomLight(colors: Palette(0), moving: false))
      .navigationTitle("Aksara")
      .toolbar { Button("Done") { setup = false } }
      .onAppear {
        if client.isEmpty { client = spotify.savedClient }
        developerSettings = SessionLogin(client: client) == nil
      }
    }.preferredColorScheme(.dark)
  }
}
