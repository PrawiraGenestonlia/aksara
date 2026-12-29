import AksaraKit
import CoreText
import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// The welcome screen previews the actual works. Only the selected landscape
/// advances its clock while the previous one dissolves over it.
private struct GalleryLandscape: View {
  let index: Int
  let suspended: Bool
  var portrait = false
  var entrance = false
  @State private var current: Int
  @State private var previous: Int?
  @State private var dissolve = false
  @State private var start = uptime()
  @State private var held: Micros = 0
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("still") private var still = false

  init(index: Int, suspended: Bool = false, portrait: Bool = false, entrance: Bool = false) {
    self.entrance = entrance
    self.portrait = portrait
    self.index = index
    self.suspended = suspended
    _current = State(initialValue: index)
  }

  var body: some View {
    let quiet = reduce || still
    let layers = previous.map { [current, $0] } ?? [current]
    ZStack {
      ForEach(layers, id: \.self) { item in
        let retiring = item != current
        let design = StageDesign(pair: ScenePair.all[ArtPiece.collection[item].pair ?? 54])
        TimelineView(
          .animation(
            minimumInterval: 1 / 24.0,
            paused: quiet || suspended || phase != .active || retiring)
        ) { _ in
          Stage(
            score: .instrumental, time: 9_000_000 + (retiring ? held : max(0, uptime() - start)),
            still: quiet, design: design, overrideMode: .world)
        }
        .transition(.identity)
        .opacity(retiring && dissolve ? 0 : 1)
      }
      LinearGradient(
        stops: [
          .init(color: paper.opacity(entrance ? 0.87 : 0.91), location: 0),
          .init(color: paper.opacity(entrance ? 0.46 : 0.68), location: 0.35),
          .init(color: paper.opacity(0.05), location: 0.74),
          .init(color: .clear, location: 1),
        ], startPoint: entrance ? .bottom : portrait ? .bottom : .leading,
        endPoint: entrance ? .top : portrait ? .top : .trailing)
      if entrance {
        LinearGradient(
          colors: [.black.opacity(0.36), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.22)
        )
      }
      LinearGradient(
        colors: [.clear, .black.opacity(0.66)], startPoint: .init(x: 0.5, y: 0.77),
        endPoint: .bottom)
    }
    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    .onChange(of: index) { _, next in
      let now = uptime()
      held = now - start
      start = now
      // Move the original surface to the outgoing layer in the same update
      // that mounts the next one. Recreating both can flash an empty frame.
      previous = quiet ? nil : current
      current = next
      dissolve = false
    }
    .task(id: current) {
      guard previous != nil else { return }
      do {
        try await Task.sleep(for: .milliseconds(110))
        withAnimation(.easeInOut(duration: 0.52)) { dissolve = true }
        try await Task.sleep(for: .milliseconds(570))
        previous = nil
      } catch {}
    }
  }
}

// Use the same serif cut as the kinetic type engine, including on tvOS.
@MainActor private let catalogueFace: CTFont? = {
  guard
    let url = Bundle.main.url(
      forResource: "InstrumentSerif-Italic", withExtension: "ttf", subdirectory: "Type"),
    let provider = CGDataProvider(url: url as CFURL), let face = CGFont(provider)
  else { return nil }
  return CTFontCreateWithGraphicsFont(face, 1, nil, nil)
}()

@MainActor private func titleFace(_ size: CGFloat) -> Font {
  guard let catalogueFace else { return .system(size: size, design: .serif).italic() }
  return Font(CTFontCreateCopyWithAttributes(catalogueFace, size, nil, nil))
}

/// The small caption lives in More while music is playing.
struct GalleryCaption: View {
  let title: String
  let number: Int
  let count: Int
  var compact = false
  var body: some View {
    HStack(spacing: 12) {
      if !compact {
        Text(String(format: "%02d", number))
          .font(.system(size: television ? 24 : 12, weight: .medium, design: .monospaced))
          .foregroundStyle(ink.opacity(0.86))
        Rectangle().fill(ink.opacity(0.56)).frame(
          width: television ? 40 : 23, height: television ? 2 : 1)
      }
      Text(verbatim: title)
        .font(
          .system(size: television ? 37 : compact ? 18 : 22, weight: .regular, design: .serif)
            .italic()
        )
        .lineLimit(compact ? 2 : 1).minimumScaleFactor(0.78)
        .fixedSize(horizontal: false, vertical: true)
    }
    .shadow(color: .black.opacity(0.64), radius: 5, y: 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title).accessibilityValue("\(number) of \(count)")
  }
}

#if os(macOS)
  /// Only this action asks Spotify for account access. The gallery and the
  /// exhibition remain available when someone cancels or declines sign-in.
  struct GallerySignIn: View {
    let spotify: SpotifySession
    var inMenu = false
    var leave: (() -> Void)?

    var body: some View {
      VStack(alignment: .leading, spacing: 9) {
        if spotify.busy {
          HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(spotify.message).font(.system(size: 14))
            if spotify.canCancel {
              Button("Cancel") {
                spotify.endLogin()
                spotify.loginError = nil
              }.tabStyle().frame(minHeight: 44)
            }
          }
        } else if inMenu {
          GalleryMenuItem(label: "Sign in to Spotify", icon: "arrow.up.right", detail: "Playlists")
          {
            leave?()
            spotify.connect(spotify.savedClient)
          }
        } else {
          Button {
            leave?()
            spotify.connect(spotify.savedClient)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              HStack(spacing: 7) {
                Text("Sign in to Spotify").font(displayFace(15, 690))
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold))
              }
              Text("Playlists, albums and Premium playback controls")
                .font(.system(size: 13)).foregroundStyle(ink.opacity(0.82))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 46, alignment: .leading)
          }
          .buttonStyle(GalleryButtonStyle(.link))
          .accessibilityLabel("Sign in to Spotify")
          .accessibilityHint("Browse playlists and albums. Control playback with Spotify Premium.")
          if let error = spotify.loginError {
            Text(error).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            if !spotify.savedClient.isEmpty {
              Button("Try signing in through your browser") {
                spotify.connect(spotify.savedClient, browser: true)
              }.tabStyle().frame(minHeight: 34)
            }
          }
        }
      }
    }
  }

#endif

struct GalleryEntrance: View {
  let session: ListeningSession
  @Binding var index: Int
  let open: () -> Void
  let enter: () -> Void
  @State private var information = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("still") private var still = false
  private var spotify: SpotifySession { session.spotify }
  private var works: [ArtPiece] { ArtPiece.collection }
  #if os(tvOS)
    @FocusState private var primary: Bool
  #endif

  private var desktop: Bool {
    #if os(macOS)
      true
    #else
      false
    #endif
  }
  private var introduction: String {
    #if os(macOS)
      "Follow Spotify on this Mac without signing in."
    #else
      "Sign in to Spotify for live scenes and lyrics."
    #endif
  }

  private func step(_ by: Int, label: String) -> some View {
    Button {
      index = (index + by + works.count) % works.count
    } label: {
      Image(systemName: by > 0 ? "chevron.right" : "chevron.left")
        .font(.system(size: television ? 29 : 15, weight: .medium)).frame(
          width: television ? 70 : 40, height: television ? 70 : 40)
    }
    .transportStyle().accessibilityLabel(label).help(label)
  }

  private func invitation(_ size: CGSize) -> some View {
    let compact = size.height < 650 || size.width < 940
    let portrait = size.width < 620
    let short = size.height < 480
    let type =
      portrait
      ? min(98, size.width * 0.225)
      : min(television ? 168 : 132, size.width * 0.12, size.height * 0.155)
    return VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: works[index].title)
        .font(titleFace(type))
        .lineLimit(1).minimumScaleFactor(0.52)
        .frame(maxWidth: portrait ? .infinity : size.width * 0.78, alignment: .leading)
        .contentTransition(reduce || still ? .identity : .opacity)
        .animation(reduce || still ? nil : .easeInOut(duration: 0.36), value: index)
        .accessibilityAddTraits(.isHeader)
      Text(introduction)
        .font(.system(size: television ? 30 : compact ? 16 : 18)).lineSpacing(3)
        .foregroundStyle(ink.opacity(0.91))
        .fixedSize(horizontal: false, vertical: true).padding(.top, short ? 0 : 5)
      if !spotify.busy || desktop {
        Button(action: open) {
          HStack(spacing: 18) {
            Text("Open Live Gallery").font(displayFace(television ? 31 : 16, 710))
            Image(systemName: "arrow.right").font(
              .system(size: television ? 28 : 16, weight: .medium))
          }
          .padding(.horizontal, 2).frame(height: television ? 58 : 49)
        }
        .primaryActionStyle()
        #if os(macOS)
          .keyboardShortcut(.defaultAction)
          .accessibilityHint(
            "Shows the current song from the Spotify desktop app without signing in."
          )
          .help("Read the current song and playback time from Spotify using macOS Automation · ⌘L")
        #else
          .accessibilityHint("Sign in with Spotify to open Live Gallery.")
            #if os(tvOS)
              .focused($primary).defaultFocus($primary, true)
            #endif
        #endif
        .disabled(spotify.busy || session.requesting || session.isApple)
        .padding(.top, short ? 12 : compact ? 21 : 29)
      }
      #if os(macOS)
        GallerySignIn(spotify: spotify)
          .disabled(session.requesting)
          .frame(maxWidth: compact ? 356 : 412, alignment: .leading)
          .padding(.top, short ? 8 : 16)
      #else
        if spotify.busy {
          HStack(spacing: 12) {
            ProgressView()
            Text(spotify.message).font(.callout)
            if spotify.canCancel {
              Button("Cancel") {
                spotify.endLogin()
                spotify.loginError = nil
              }.tabStyle()
            }
          }.padding(.top, 16)
        } else if let error = spotify.loginError {
          Text(error).font(.callout)
            .frame(maxWidth: television ? 720 : 420, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
          #if os(iOS)
            Button("Sign in through browser") {
              spotify.connect(spotify.savedClient, browser: true)
            }.tabStyle()
          #endif
        }
      #endif
      #if AKSARA_APPLE_MUSIC
        if !spotify.busy { AppleConnection(session: session).padding(.top, 12) }
      #endif
    }.shadow(color: .black.opacity(0.35), radius: 12, y: 2)
  }

  private var links: some View {
    HStack(spacing: television ? 18 : 8) {
      Button(action: enter) {
        Label("Enter exhibition", systemImage: "photo.artframe").fontWeight(.medium)
          .frame(height: 44)
      }.tabStyle().help("Explore eight original works without music")
      Rectangle().fill(ink.opacity(0.32)).frame(width: 1, height: television ? 29 : 14)
      Button {
        information = true
      } label: {
        Text("Privacy & credits").frame(height: 44)
      }.tabStyle()
    }.font(.system(size: television ? 26 : 13)).lineLimit(1).minimumScaleFactor(0.83)
  }

  private var catalogue: some View {
    HStack(spacing: television ? 14 : 5) {
      step(-1, label: "Previous artwork")
      HStack(spacing: television ? 12 : 7) {
        Text(String(format: "%02d", index + 1))
        Rectangle().fill(ink.opacity(0.58)).frame(width: television ? 54 : 30, height: 1)
        Text(String(format: "%02d", works.count)).opacity(0.72)
      }
      .font(.system(size: television ? 24 : 13, weight: .medium, design: .monospaced))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Artwork \(index + 1) of \(works.count)")
      step(1, label: "Next artwork")
    }
    .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
  }

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      let inset = television ? 22 : min(106, size.width * 0.064)
      ZStack(alignment: .leading) {
        GalleryLandscape(index: index, suspended: information, entrance: true)
        ViewThatFits(in: .vertical) {
          layout(size)
          ScrollView { layout(size) }
        }.padding(.horizontal, inset)
          .padding(.vertical, size.height < 480 ? 4 : min(50, size.height * 0.032))
      }.frame(width: size.width, height: size.height, alignment: .leading)
    }
    .background(paper.ignoresSafeArea()).foregroundStyle(ink).tint(ink)
    .sheet(isPresented: $information) { ArtInformation() }
  }

  private func layout(_ size: CGSize) -> some View {
    let short = size.height < 480
    let mark: CGFloat = television ? 74 : short ? 32 : 42
    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        AksaraMark().frame(width: mark, height: mark).accessibilityHidden(true)
        Spacer()
        catalogue
      }
      Spacer(minLength: short ? 3 : 18)
      invitation(size)
      Spacer(minLength: short ? 4 : 22).frame(maxHeight: short ? 6 : size.height * 0.056)
      links
    }
  }
}

struct GalleryWaiting: View {
  let index: Int
  let spotify: SpotifySession
  let message: String
  let leave: () -> Void
  let settings: () -> Void
  @Binding var options: Bool
  #if os(macOS)
    private var spotifyURL: URL? {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client")
    }
    private var guidance: String {
      if spotify.readingDesktop && spotifyURL == nil && !spotify.needsAutomation {
        return
          "Install the Spotify app on this Mac, or sign in below to follow music on another device."
      }
      return message
    }
  #else
    private var guidance: String { message }
  #endif
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        GalleryLandscape(index: index, portrait: geo.size.width < 620)
        VStack(alignment: .leading, spacing: 16) {
          #if os(macOS)
            GalleryFullScreen().frame(maxWidth: .infinity, alignment: .trailing)
          #endif
          Spacer()
          Text("Live Gallery")
            .font(.system(size: min(television ? 118 : 80, geo.size.width * 0.12), design: .serif))
          Text(guidance).font(.system(size: television ? 31 : 17)).lineSpacing(4)
            .foregroundStyle(ink.opacity(0.9))
            .frame(maxWidth: television ? 720 : 408, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
          if !spotify.readingDesktop {
            Button("Open library", action: leave).primaryActionStyle()
          }
          #if os(macOS)
            if spotify.needsAutomation {
              Button("Try again") { spotify.retryDesktop() }.primaryActionStyle()
            } else if spotify.readingDesktop, let url = spotifyURL {
              Button("Open Spotify") { NSWorkspace.shared.open(url) }
                .primaryActionStyle().help("Open the Spotify app to choose a song")
            }
            if spotify.readingDesktop {
              GallerySignIn(spotify: spotify, leave: leave).padding(.top, 6)
            }
          #endif
          Spacer()
          HStack {
            GalleryCaption(
              title: ArtPiece.collection[index].title, number: index + 1,
              count: ArtPiece.collection.count)
            Spacer()
            #if os(macOS)
              GalleryMore(hint: "Back and settings") { options = true }
                .popover(isPresented: $options, arrowEdge: .bottom) {
                  VStack(spacing: 2) {
                    GalleryMenuItem(
                      label: spotify.readingDesktop ? "Back to welcome" : "Back to library",
                      icon: "arrow.uturn.backward", detail: spotify.readingDesktop ? "Esc" : "⌘2"
                    ) {
                      options = false
                      leave()
                    }
                    GalleryMenuItem(label: "Settings…", icon: "gearshape", detail: "⌘,") {
                      options = false
                      settings()
                    }
                  }
                  .padding(12).frame(width: 252)
                  .foregroundStyle(ink).preferredColorScheme(.dark)
                }
            #else
              Button(action: settings) {
                Image(systemName: "gearshape").font(.system(size: television ? 34 : 19))
                  .frame(width: 44, height: 44)
              }.transportStyle().accessibilityLabel("Settings")
            #endif
          }.frame(height: television ? 76 : 44)
        }.padding(.horizontal, geo.size.width < 620 ? 24 : 34).padding(.vertical, 19)
      }
    }
    #if os(tvOS)
      .onExitCommand(perform: leave)
    #endif
  }
}
