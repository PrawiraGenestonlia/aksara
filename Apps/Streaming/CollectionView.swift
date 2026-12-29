import AksaraKit
import AksaraServices
import SwiftUI

private enum Order: String, CaseIterable {
  case original = "Saved order"
  case title = "Title"
  case artist = "Artist or owner"
  var next: Self {
    switch self {
    case .original: .title
    case .title: .artist
    case .artist: .original
    }
  }
}

/// Keep the loaded shelf intact behind a lifted jacket. Its query, pages, focus
/// and scroll offset all survive when the listener puts the record back.
@MainActor @Observable private final class CollectionPage {
  var entries: [Release] = []
  var next: Int?
  var offset = 0
  var loading = true
  var error: String?
  var retry = 0
  var query = "" {
    didSet { if catalog && oldValue != query { resetSearch() } }
  }
  var catalog = false {
    didSet { if oldValue != catalog { resetSearch() } }
  }
  private func resetSearch() {
    generation += 1
    entries = []
    next = nil
    offset = 0
    retry += 1
    completed = nil
    error = nil
    loading = true
  }
  var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
  var order: Order = .original
  var searching = false
  private var generation = 0
  private var completed: (offset: Int, retry: Int)?
  var filter: String { catalog ? "" : term }
  var scan: String? {
    guard !catalog, error == nil, !loading, let next, !filter.isEmpty || order != .original else {
      return nil
    }
    return "\(next):\(filter):\(order.rawValue)"
  }

  func advance(_ expected: Int? = nil) {
    guard error == nil, !loading, let next, next > offset, expected == nil || next == expected
    else { return }
    loading = true
    offset = next
  }

  func load(_ session: ListeningSession, _ shelf: Shelf, parent: Release? = nil) async {
    // Reappearing after the detail view or a sheet can restart a SwiftUI
    // task. A playlist may include duplicates, so deduplicate requests, not songs.
    if let completed, completed.offset == offset, completed.retry == retry { return }
    generation += 1
    let request = generation
    let start = offset
    loading = true
    error = nil
    defer { if request == generation { loading = false } }
    do {
      let search = catalog ? term : nil
      if let search, search.isEmpty { return }
      if catalog && start == 0 { try await Task.sleep(for: .milliseconds(350)) }
      let result = try await session.library(shelf, parent: parent, offset: start, catalog: search)
      try Task.checkCancellation()
      guard generation == request, start == offset else { return }
      if let cursor = result.next, cursor <= start { throw FormatError.invalid }
      if start == 0 { entries.removeAll(keepingCapacity: true) }
      if parent == nil {
        var seen = Set(entries.map(\.uri))
        entries += result.entries.filter { seen.insert($0.uri).inserted }
      } else {
        // Playlists may contain the same song more than once.
        entries += result.entries
      }
      completed = (start, retry)
      next = result.next
    } catch {
      guard !Task.isCancelled, generation == request, start == offset else { return }
      #if AKSARA_APPLE_MUSIC
        if let error = error as? MusicProblem {
          self.error = error.localizedDescription
          return
        }
      #endif
      self.error = (error as? SpotifySession.Problem)?.localizedDescription ?? "Couldn’t load these records."
    }
  }
  func visible(in releases: [Release], favorites: Set<String> = [], only: Bool = false) -> [Int] {
    let query = filter
    let found = releases.indices.filter { index in
      let e = releases[index]
      return (!only || favorites.contains(e.id))
        && (query.isEmpty || (e.name + " " + e.detail).localizedStandardContains(query))
    }
    guard order != .original || !favorites.isEmpty else { return found }
    return found.sorted { a, b in
      let x = releases[a]
      let y = releases[b]
      if favorites.contains(x.id) != favorites.contains(y.id) { return favorites.contains(x.id) }
      switch order {
      case .original: return a < b
      case .title: return x.name.localizedStandardCompare(y.name) == .orderedAscending
      case .artist: return x.detail.localizedStandardCompare(y.detail) == .orderedAscending
      }
    }
  }
}

// A visibility threshold on the last shelf starts the next fetch. Keep the
// fetch on the parent so recycling a row never cancels it. Searches continue
// past the viewport, including through pages with no matches.
private struct SearchPages: ViewModifier {
  let page: CollectionPage
  var all = false
  func body(content: Content) -> some View {
    let cursor = page.next
    let target = all && !page.loading && page.error == nil ? cursor.map(String.init) : page.scan
    content.task(id: target) {
      guard target != nil else { return }
      do { try await Task.sleep(for: .milliseconds(245)) } catch { return }
      if !Task.isCancelled { page.advance(cursor) }
    }
  }
}

private struct PageEnd: View {
  let page: CollectionPage
  let empty: Bool
  var body: some View {
    VStack(spacing: 12) {
      if let error = page.error {
        if !page.filter.isEmpty && !page.entries.isEmpty {
          Text("Search incomplete").font(.headline)
        }
        Text(error).multilineTextAlignment(.center)
        Button("Try again") { page.retry += 1 }.tabStyle()
      } else if page.loading || page.next != nil {
        HStack(spacing: 12) {
          ProgressView().accessibilityLabel("Loading music")
          if !page.filter.isEmpty { Text("Searching all records…").foregroundStyle(.secondary) }
        }
        .frame(minHeight: 42)
        .id("\(page.next ?? -1)-\(page.filter.isEmpty)-\(page.loading)")
        .onScrollVisibilityChange(threshold: 0.05) { visible in
          if visible && page.filter.isEmpty { page.advance() }
        }
      } else if empty {
        Text(
          page.catalog
            ? (page.term.isEmpty ? "Search the Apple Music catalog." : "No matches in Apple Music.")
            : page.filter.isEmpty ? "Nothing saved here yet." : "No matches on these shelves."
        )
        .foregroundStyle(.secondary)
      }
    }.padding(.vertical, 18).frame(maxWidth: .infinity)
  }
}

private struct FindRecord: View {
  @Bindable var page: CollectionPage
  @FocusState private var typing: Bool
  var body: some View {
    HStack(spacing: 12) {
      TextField("Find a title or artist", text: $page.query)
        #if !os(tvOS)
          .textFieldStyle(.roundedBorder)
        #endif
        .focused($typing)
      Button {
        page.order = page.order.next
      } label: {
        Label(
          page.catalog && page.order == .original ? "Relevance" : page.order.rawValue,
          systemImage: "arrow.up.arrow.down"
        ).lineLimit(1).fixedSize()
      }.tabStyle().help("Change sort order")
    }.onAppear { typing = true }
  }
}

struct CollectionView: View {
  let session: ListeningSession
  let settings, exhibit, lyrics, now: () -> Void
  let find, back: Int
  let start: (Release, Release?) -> Void
  @State private var page = CollectionPage()
  @State private var shelf: Shelf = .playlists
  @State private var recent = false
  @State private var opened: Release?
  @State private var detail = CollectionPage()
  @AppStorage("playlistPins") private var spotifyPins = ""
  @AppStorage("applePlaylistPins") private var applePins = ""
  private var pins: String {
    get { session.isApple ? applePins : spotifyPins }
    nonmutating set { if session.isApple { applePins = newValue } else { spotifyPins = newValue } }
  }
  @State private var pinnedOnly = false
  @FocusState private var tab: Shelf?
  @FocusState private var record: String?
  @State private var lifted = false
  @State private var returning = false
  @State private var hovered: String?
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("still") private var still = false
  private var motion: Bool { !reduce && !still }
  private var active: CollectionPage { opened == nil ? page : detail }
  private var favorites: Set<String> { Set(pins.split(separator: ",").map(String.init)) }
  private func favorite(_ item: Release) {
    var set = favorites
    if set.remove(item.id) == nil { set.insert(item.id) }
    pins = set.sorted().joined(separator: ",")
    if set.isEmpty { pinnedOnly = false }
  }
  private func search() {
    if active.searching {
      active.catalog = false
      active.query = ""
    }
    active.searching.toggle()
  }
  private func exitPage() {
    if active.searching {
      search()
    } else if let item = opened {
      guard !returning else { return }
      returning = true
      withAnimation(motion ? .easeInOut(duration: 0.19) : nil) {
        lifted = false
      } completion: {
        opened = nil
        returning = false
        // Request focus after the shelf is enabled again. The current tab
        // is only the default on first entry.
        record = item.uri
      }
    } else if session.track != nil {
      now()
    }
  }
  private func change(_ choice: Shelf, recently: Bool = false) {
    guard shelf != choice || recent != recently else { return }
    pinnedOnly = false
    recent = recently
    shelf = choice
    page = CollectionPage()
  }
  private func choose(_ item: Release) {
    if item.shelf == .songs {
      start(item, nil)
      return
    }
    detail = CollectionPage()
    lifted = !motion
    opened = item
  }
  var body: some View {
    GeometryReader { box in
      let w = box.size.width
      let margin: CGFloat = television ? 48 : w < 600 ? 16 : 44
      #if os(macOS)
        let wide = w > 1050
      #else
        let wide = w > 680
      #endif
      ZStack {
        VStack(spacing: 0) {
          header(wide: wide).padding(.horizontal, margin)
          if session.hasLibrary {
            if page.searching {
              if session.isApple && !recent {
                Picker("Search in", selection: $page.catalog) {
                  Text("Library").tag(false)
                  Text("Apple Music").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth: television ? 720 : 330)
                  .padding(.bottom, 12).onChange(of: page.catalog) { pinnedOnly = false }
              }
              FindRecord(page: page).padding(.horizontal, margin).padding(.bottom, 12)
            }
            cabinet(w, margin)
              .modifier(SearchPages(page: page, all: pinnedOnly && !recent))
            if wide { selectionCaption }
            if let track = session.track {
              NowSpinning(
                track: track, wide: wide, action: now,
                resume: !track.playing && session.canControl && track.allows(.play)
                  ? { session.send(.play, song: track.song) } : nil)
            } else if session.changing {
              ProgressView().frame(height: television ? 94 : 66)
            } else {
              HStack(spacing: television ? 40 : 16) {
                if session.isApple || wide || session.message == "Private session" {
                  Text(session.message).font(.callout).foregroundStyle(ivory.opacity(0.82))
                    .lineLimit(2)
                  Spacer()
                }
                if session.isApple {
                  Button(action: settings) {
                    Label("Music source", systemImage: "music.note")
                      .frame(minHeight: 44)
                  }.tabStyle()
                } else {
                  Button {
                    session.spotify.showOutputs()
                  } label: {
                    Label(
                      session.spotify.destination.map { "Speaker · " + $0.shortName }
                        ?? "Choose speaker",
                      systemImage: "hifispeaker.2"
                    )
                    .lineLimit(1).frame(minHeight: 44)
                  }.tabStyle().accessibilityLabel("Choose speaker")
                }
              }.padding(.horizontal, margin).frame(maxWidth: .infinity).frame(
                height: television ? 94 : 66
              )
              .background(
                Color(pigment: 0x151310).ignoresSafeArea(edges: [.horizontal, .bottom]))
            }
          } else {
            Spacer()
            Connection(spotify: session.spotify)
            Spacer()
          }
        }
        #if !os(tvOS)
          .opacity(lifted ? 0 : 1)
        #endif
        .allowsHitTesting(opened == nil).disabled(opened != nil).accessibilityHidden(opened != nil)
        if let item = opened {
          Gatefold(
            session: session, item: item, page: detail, open: lifted,
            favorite: favorites.contains(item.id), toggle: { favorite(item) }, back: exitPage,
            search: search,
            play: { start($0, $0.shelf == .songs ? item : nil) }
          )
          .id(item.uri).transition(.identity)
          .onAppear {
            if motion {
              withAnimation(.timingCurve(0.22, 0.85, 0.21, 1, duration: 0.29)) { lifted = true }
            }
          }
        }
      }
    }
    .overlayPreferenceValue(SleeveBounds.self) { bounds in
      if let item = opened, let page = bounds[.page] {
        GeometryReader { proxy in
          let end = proxy[page]
          let start = bounds[.rack].map { proxy[$0] } ?? end
          let frame = lifted ? end : start
          RecordSet(
            title: item.name, url: item.cover, side: end.height, reveal: lifted ? 0.63 : 0.39,
            rotation: motion && lifted ? 82 : 0, tilt: motion && lifted ? -7 : 0
          )
          .scaleEffect(lifted ? 1 : start.height / max(1, end.height))
          .shadow(color: .black.opacity(0.55), radius: lifted ? 18 : 8, y: lifted ? 14 : 4)
          .position(x: frame.midX, y: frame.midY)
          .allowsHitTesting(false)
        }.allowsHitTesting(false)
      }
    }
    .background(RecordWall())
    .task(id: "\(shelf.rawValue)-\(recent)-\(page.offset)-\(page.retry)-\(session.hasLibrary)") {
      guard session.hasLibrary, !recent else { return }
      await page.load(session, shelf)
    }
    .onChange(of: find, initial: true) { _, n in if n > 0 { active.searching = true } }
    .onChange(of: back) { exitPage() }
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      .task {
        let args = previewArguments
        guard session.proof, args.contains("--preview-library"), args.contains("--shelf-tour")
        else { return }
        do {
          try await Task.sleep(for: .seconds(0.7))
          record = page.entries.first?.uri
          try await Task.sleep(for: .seconds(2.3))
          tab = .albums
          change(.albums)
          try await Task.sleep(for: .seconds(1.3))
          guard let item = page.entries.first else { return }
          record = item.uri
          try await Task.sleep(for: .seconds(1.2))
          choose(item)
          try await Task.sleep(for: .seconds(3.5))
          start(item, nil)
        } catch {}
      }
    #endif
    #if os(tvOS)
      .defaultFocus($tab, shelf)
      .onExitCommand(
        perform: opened == nil && session.track == nil && !page.searching ? nil : { exitPage() })
    #else
      .galleryRowStyle()
    #endif
  }
  private var selectionCaption: some View {
    let releases = recent ? session.recent : page.entries
    let uri = hovered ?? record
    let item = uri.flatMap { id in releases.first { $0.uri == id } }
    return HStack(spacing: television ? 30 : 14) {
      if let item {
        Text(verbatim: item.name).font(displayFace(television ? 30 : 17, 640))
          .lineLimit(2).minimumScaleFactor(0.74)
        Spacer(minLength: 8)
        Label(
          item.shelf == .songs ? "Play song" : "Open track list",
          systemImage: item.shelf == .songs ? "play.fill" : "music.note.list"
        )
        .font(television ? .system(size: 25, weight: .semibold) : .subheadline.weight(.semibold))
        .foregroundStyle(brass).fixedSize()
      }
    }
    .frame(maxWidth: .infinity).padding(.horizontal, television ? 72 : 44)
    .frame(height: television ? 76 : 48)
    .background(.black.opacity(item == nil ? 0 : 0.22))
    .accessibilityHidden(true)
  }
  private func tools(_ wide: Bool) -> some View {
    HStack(spacing: television ? 18 : 5) {
      if !wide { Spacer(minLength: 0) }
      if session.hasLibrary {
        if shelf == .playlists && !page.catalog && !favorites.isEmpty {
          Button {
            pinnedOnly.toggle()
          } label: {
            Image(systemName: pinnedOnly ? "heart.fill" : "heart").frame(
              minWidth: 44, minHeight: 44)
          }.transportStyle().accessibilityLabel("Favorite playlists")
        }
        Button(action: search) {
          Image(systemName: page.searching ? "xmark" : "magnifyingglass").frame(
            minWidth: 44, minHeight: 44)
        }.transportStyle().accessibilityLabel(page.searching ? "Close search" : "Find").help(
          "Find or sort")
      }
      if !session.isApple {
        Button(action: lyrics) {
          HStack(spacing: television ? 12 : 7) {
            Image(systemName: "waveform")
            if wide || television {
              Text("Live Gallery").font(.system(size: television ? 29 : 14, weight: .semibold))
            }
          }
          .padding(.horizontal, television ? 24 : wide ? 10 : 0)
          .frame(minWidth: 44, minHeight: 44).fixedSize()
        }.transportStyle().accessibilityLabel("Live Gallery")
          .help("Open the artwork and lyrics for Now Playing")
      } else {
        showLyrics
      }
      Button(action: exhibit) {
        ViewThatFits(in: .horizontal) {
          if wide {
            Label("Exhibition", systemImage: "photo.artframe")
              .font(.system(size: television ? 29 : 16, weight: .medium))
              .padding(.horizontal, television ? 24 : 10).fixedSize()
          }
          Image(systemName: "photo.artframe")
        }.frame(minWidth: 44, minHeight: 44)
      }.transportStyle().accessibilityLabel("Enter exhibition").help("Enter exhibition")
      Button(action: settings) {
        Image(systemName: "gearshape").frame(minWidth: 44, minHeight: 44)
      }.transportStyle().accessibilityLabel("Settings").help("Settings")
    }.font(.system(size: television ? 32 : 18, weight: .medium))
  }
  private var showLyrics: some View {
    Button(action: lyrics) {
      Image(systemName: "quote.bubble").frame(minWidth: 44, minHeight: 44)
    }.transportStyle().accessibilityLabel("Show lyrics")
      .help("Show lyrics for Now Playing").accessibilityHint("Follow the current song without starting playback.")
  }
  private func section(_ name: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(name).font(displayFace(television ? 31 : 17, on ? 710 : 510)).lineLimit(1)
        .minimumScaleFactor(0.76)
        .opacity(on ? 1 : 0.72).frame(minHeight: 44)
        .overlay(alignment: .bottom) {
          if on { Capsule().fill(brass).frame(height: 2.5).offset(y: television ? 12 : -1) }
        }
    }.tabStyle().accessibilityAddTraits(on ? .isSelected : [])
  }
  private func tabs(_ wide: Bool) -> some View {
    HStack(spacing: wide ? (television ? 28 : 32) : 0) {
      ForEach(Shelf.allCases, id: \.self) { s in
        if !wide && s != .playlists { Spacer(minLength: 6) }
        section(s.rawValue, on: shelf == s && !recent) { change(s) }.focused($tab, equals: s)
      }
      if !session.recent.isEmpty {
        if !wide { Spacer(minLength: 6) }
        section("Recent", on: recent) { change(.songs, recently: true) }
      }
    }
  }
  private var libraryTitle: String {
    if session.isApple { return "Apple Music" }
    #if os(macOS)
      return "Library"
    #else
      return "Record shelf"
    #endif
  }
  private func header(wide: Bool) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        HStack(spacing: 10) {
          AksaraMark().frame(width: television ? 52 : 32, height: television ? 52 : 32)
          Text(libraryTitle).font(
            .system(size: television ? 39 : 23, weight: .medium, design: .serif)
          )
          .tracking(-0.65).lineLimit(1).minimumScaleFactor(0.7)
        }.foregroundStyle(ivory)
        if wide && session.hasLibrary {
          Spacer(minLength: 12)
          tabs(wide)
        }
        Spacer(minLength: 10)
        tools(wide)
      }
      if !wide && session.hasLibrary { tabs(wide) }
    }.padding(.top, television ? 6 : 12).padding(.bottom, television ? 14 : 9)
  }
  private func cabinet(_ width: CGFloat, _ margin: CGFloat) -> some View {
    let releases = recent ? session.recent : page.entries
    let filter = shelf == .playlists && !recent
    let ids = page.visible(
      in: releases, favorites: filter ? favorites : [], only: filter && pinnedOnly)
    let n = television ? 5 : min(7, max(2, Int(width / 235)))
    let cell = max(1, (width - 2 * margin) / CGFloat(n))
    let side = cell * (television ? 0.586 : width < 600 ? 0.67 : 0.65)
    let depth = min(28, side * 0.082)
    let head = side * 0.15
    return ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(0..<((ids.count + n - 1) / n), id: \.self) { row in
          HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { col in
              let i = row * n + col
              if i < ids.count {
                let entry = releases[ids[i]]
                tile(entry, side: side, depth: depth).frame(width: cell).id(entry.uri)
              } else {
                Color.clear.frame(width: cell, height: 1)
              }
            }
          }
          .onScrollVisibilityChange(threshold: 0.10) { visible in
            if visible && !recent && page.filter.isEmpty && row == max(0, (ids.count - 1) / n - 1) {
              page.advance()
            }
          }
          .padding(.top, head)
          .frame(maxWidth: .infinity)
          .background(alignment: .top) {
            Ledge().frame(height: depth).padding(.horizontal, television ? -90 : 0).offset(
              y: head + side - depth * 0.23)
          }
          .padding(.bottom, side * 0.067)
        }
        if !recent {
          PageEnd(page: page, empty: ids.isEmpty)
        } else if ids.isEmpty {
          Text("No recent matches").padding()
        }
      }
      .padding(.bottom, 18)
      .frame(maxWidth: .infinity)
    }
    .id(recent ? "recent" : shelf.rawValue)
    .background(Color.clear)
    .ignoresSafeArea(edges: .horizontal)
    .scrollIndicators(.hidden)
    #if !os(tvOS)
      .refreshable {
        if !recent {
          page.offset = 0
          page.retry += 1
        }
      }
    #endif
  }
  private func tile(_ entry: Release, side: CGFloat, depth: CGFloat) -> some View {
    let loved = entry.shelf == .playlists && favorites.contains(entry.id)
    return Button {
      choose(entry)
    } label: {
      ShelfJacket(
        entry: entry, side: side, depth: depth, loved: loved, empty: opened?.uri == entry.uri,
        motion: motion)
    }
    .buttonStyle(LiftStyle()).focusEffectDisabled().focused($record, equals: entry.uri)
    #if os(macOS)
      .onHover { inside in
        if inside { hovered = entry.uri } else if hovered == entry.uri { hovered = nil }
      }
      .onDisappear { if hovered == entry.uri { hovered = nil } }
    #endif
    .accessibilityLabel(entry.name + ", " + entry.detail)
    #if os(macOS)
      .help(entry.name + " · " + (entry.shelf == .songs ? "Play song" : "Open track list"))
    #endif
    .accessibilityHint(entry.shelf == .songs ? "Play song" : "Open track list")
    #if !os(tvOS)
      .contextMenu {
        Button("Play") { start(entry, nil) }
        if entry.shelf == .playlists {
          Button(loved ? "Unfavorite" : "Favorite") { favorite(entry) }
        }
      }
    #endif
  }
}

/// Resolve both positions in the same coordinate space, even when the
/// selection is several pages down or the window resizes mid-flight.
private struct SleeveBounds: PreferenceKey {
  enum Place { case rack, page }
  static var defaultValue: [Place: SwiftUI.Anchor<CGRect>] { [:] }
  static func reduce(
    value: inout [Place: SwiftUI.Anchor<CGRect>], nextValue: () -> [Place: SwiftUI.Anchor<CGRect>]
  ) {
    value.merge(nextValue()) { _, next in next }
  }
}

extension EnvironmentValues {
  @Entry fileprivate var sleeveHeld: Bool = false
}
private struct LiftStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.88 : 1).environment(
      \.sleeveHeld, configuration.isPressed)
  }
}
private struct ShelfJacket: View {
  let entry: Release
  let side, depth: CGFloat
  let loved, empty: Bool
  let motion: Bool
  @Environment(\.sleeveHeld) private var held
  @State private var hover = false
  @Environment(\.isFocused) private var focused
  var body: some View {
    let up = focused || hover || held
    VStack(spacing: 0) {
      ZStack {
        if !empty {
          RecordSet(
            title: entry.name, url: entry.cover, side: side, reveal: up && motion ? 0.46 : 0.18,
            rotation: up && motion ? 34 : 0, tilt: up && motion ? -8 : 0
          )
          .shadow(color: .black.opacity(up ? 0.72 : 0.5), radius: up ? 10 : 4, y: up ? 14 : 3)
          .scaleEffect(up && motion ? 1.045 : 1)
          .offset(y: up && motion ? -side * 0.104 : 0)
        }
      }.frame(width: side * 1.48, height: side)
        .anchorPreference(key: SleeveBounds.self, value: .bounds) { empty ? [.rack: $0] : [:] }
        .background {
          RadialGradient(
            colors: [brass.opacity(up ? 0.32 : 0.16), .clear], center: .center, startRadius: 0,
            endRadius: side * 0.82
          )
          .padding(-side * 0.21)
        }
        .overlay(alignment: .bottom) {
          Ellipse().fill(.black.opacity(0.55)).frame(
            width: side * 1.29, height: max(2, side * 0.032)
          ).blur(radius: 2)
        }
      VStack(spacing: 3) {
        HStack(spacing: 5) {
          if loved { Image(systemName: "heart.fill").font(.caption).foregroundStyle(brass) }
          Text(verbatim: entry.name).font(displayFace(television ? 28 : side < 130 ? 14 : 16, 650))
        }.foregroundStyle(up ? brass : ivory)
        Text(verbatim: entry.detail)
          .font(.system(size: television ? 22 : side < 130 ? 12 : 13))
          .foregroundStyle(ivory.opacity(0.67))
      }.lineLimit(1).padding(.top, depth + 9).frame(maxWidth: side * 1.32)
        .overlay(alignment: .bottom) {
          if up { Capsule().fill(brass).frame(width: 40, height: 3).offset(y: 8) }
        }
    }.contentShape(Rectangle())
      .overlay(alignment: .topTrailing) {
        if up && !empty {
          Image(systemName: entry.shelf == .songs ? "play.fill" : "music.note.list")
            .font(.system(size: television ? 20 : 12, weight: .bold))
            .foregroundStyle(paper).frame(width: television ? 42 : 26, height: television ? 42 : 26)
            .background(brass, in: Circle())
            .overlay(Circle().stroke(paper.opacity(0.84), lineWidth: television ? 3 : 1.5))
            .shadow(color: .black.opacity(0.49), radius: 5, y: 4)
            .offset(x: -side * 0.088, y: side * 0.20)
            .accessibilityHidden(true)
        }
      }
      .animation(motion ? .spring(duration: 0.19, bounce: 0.025) : nil, value: up)
      #if !os(tvOS)
        .onHover { hover = $0 }.onDisappear { hover = false }
      #endif
  }
}

private struct Gatefold: View {
  let session: ListeningSession
  let item: Release
  let page: CollectionPage
  let open: Bool
  let favorite: Bool
  let toggle, back, search: () -> Void
  let play: (Release) -> Void
  @FocusState private var playFocused: Bool
  @State private var linerHeight: CGFloat?
  var body: some View {
    GeometryReader { box in
      let w = box.size.width
      let h = box.size.height
      let wide = w > 660 || w > h
      let side = max(65, min(w * (wide ? 0.262 : 0.46), h * (wide ? 0.46 : 0.264)))
      let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 14))
      VStack(spacing: 0) {
        HStack {
          Button(action: back) {
            Label("Back", systemImage: "chevron.left").frame(minHeight: 44)
          }.tabStyle()
          Spacer()
          if item.shelf == .playlists {
            Button(action: toggle) {
              Image(systemName: favorite ? "heart.fill" : "heart").frame(
                minWidth: 44, minHeight: 44)
            }.transportStyle().accessibilityLabel(favorite ? "Unfavorite" : "Favorite")
          }
          Button(action: search) {
            Image(systemName: page.searching ? "xmark" : "magnifyingglass").frame(
              minWidth: 44, minHeight: 44)
          }.transportStyle().accessibilityLabel(page.searching ? "Close search" : "Find")
        }.font(television ? .headline : .body.weight(.medium)).opacity(open ? 1 : 0)
        if page.searching { FindRecord(page: page).padding(.bottom, 8) }
        layout {
          if wide || !page.searching {
            VStack(spacing: television ? 22 : wide ? 15 : 9) {
              Color.clear.frame(width: side * 1.7, height: side)
                .anchorPreference(key: SleeveBounds.self, value: .bounds) { [.page: $0] }
                .padding(.bottom, wide ? 14 : 5)
                .accessibilityHidden(true)
              VStack(spacing: 5) {
                Text(verbatim: item.name).font(
                  .system(
                    size: television ? 56 : wide ? min(38, h * 0.058) : 25, weight: .medium,
                    design: .serif)
                )
                .lineLimit(wide && h > 560 ? 2 : 1).minimumScaleFactor(0.72)
                Text(verbatim: credit).font(television ? .system(size: 26) : .subheadline)
                  .lineLimit(1).foregroundStyle(ivory.opacity(0.76))
              }.multilineTextAlignment(.center).opacity(open ? 1 : 0)
              Button {
                play(item)
              } label: {
                Label(
                  item.shelf == .albums ? "Play album" : "Play playlist", systemImage: "play.fill"
                )
                .font(television ? .headline : .body.bold()).padding(.vertical, 4)
              }.primaryActionStyle().focused($playFocused).opacity(open ? 1 : 0.05)
            }
            .frame(width: wide ? w * 0.465 : nil).padding(.top, wide ? 0 : 6)
          }
          liner.opacity(open ? 1 : 0)
        }.frame(
          maxWidth: .infinity, maxHeight: .infinity,
          alignment: page.searching && !wide ? .top : .center)
      }.padding(.horizontal, television ? 58 : wide ? 30 : 16)
        .padding(.top, television ? 12 : 10).padding(.bottom, television ? 42 : wide ? 24 : 8)
    }
    .background {
      RecordWall().overlay(Color.black.opacity(0.37)).opacity(open ? 1 : 0)
    }
    .onAppear {
      playFocused = true
    }
    .modifier(SearchPages(page: page))
    .task(id: "\(page.offset)-\(page.retry)") { await page.load(session, .songs, parent: item) }
    #if os(tvOS)
      .defaultFocus($playFocused, true, priority: .userInitiated)
    #endif
  }
  private var credit: String {
    let n = page.entries.count
    guard n > 0 else { return item.detail }
    let minutes =
      page.entries.reduce(0) { $0 + min(86_400_000, max(0, $1.durationMS ?? 0)) } / 60000
    let count = String(n) + (page.next == nil ? "" : "+") + (n == 1 ? " track" : " tracks")
    return item.detail + "  ·  " + count
      + (minutes > 0 && page.next == nil ? "  ·  \(minutes) min" : "")
  }
  private var liner: some View {
    let ids = page.visible(in: page.entries)
    let entries = page.entries
    return ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(ids, id: \.self) { i in
          let song = entries[i]
          let playing = session.track?.song.id == song.id
          Button {
            play(song)
          } label: {
            HStack(spacing: television ? 24 : 12) {
              Group {
                if playing {
                  Image(systemName: "waveform")
                } else {
                  Text(String(format: "%02d", i + 1)).monospacedDigit()
                }
              }.frame(minWidth: television ? 58 : 24).foregroundStyle(
                playing ? brass : ivory.opacity(0.60))
              VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: song.name).font(displayFace(television ? 31 : 16, 640)).lineLimit(1)
                if song.detail != item.detail {
                  Text(verbatim: song.detail).font(television ? .system(size: 23) : .subheadline)
                    .opacity(0.65).lineLimit(1)
                }
              }
              Spacer(minLength: 2)
              if let ms = song.durationMS {
                Text(String(format: "%d:%02d", max(ms, 0) / 60000, max(ms, 0) / 1000 % 60))
                  .monospacedDigit().opacity(0.7)
              }
              Image(systemName: "play.fill").font(.caption).opacity(0.72)
            }.font(television ? .system(size: 24) : .subheadline).foregroundStyle(
              playing ? brass : ivory
            )
            .frame(maxWidth: .infinity, minHeight: television ? 82 : 59)
            .contentShape(Rectangle())
          }.outlineStyle().accessibilityHint("Play from this track")
            .onScrollVisibilityChange(threshold: 0.05) { visible in
              if visible && page.filter.isEmpty && i == ids.dropLast(5).last { page.advance() }
            }
          if i != ids.last { Divider().opacity(0.52) }
        }
        if ids.isEmpty || page.loading || page.next != nil || page.error != nil {
          PageEnd(page: page, empty: ids.isEmpty)
        }
      }.padding(television ? 28 : 16)
        .onGeometryChange(for: CGFloat.self) { proxy in
          ceil(proxy.size.height)
        } action: { height in
          if height > 0 { linerHeight = height }
        }
    }.frame(
      maxWidth: .infinity,
      maxHeight: (ids.count > 8 || page.loading) ? .infinity : (linerHeight ?? .infinity)
    )
    .background(.black.opacity(0.27), in: RoundedRectangle(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ivory.opacity(0.12)))
    .padding(.trailing, television ? 40 : 0)
  }
}

private struct NowSpinning: View {
  let track: PlayingTrack
  let wide: Bool
  let action: () -> Void
  let resume: (() -> Void)?
  private var jacketInset: CGFloat {
    #if os(macOS)
      6
    #else
      0
    #endif
  }
  var body: some View {
    HStack(spacing: television ? 32 : 14) {
      Button(action: action) {
        HStack(spacing: television ? 24 : 14) {
          Jacket(url: track.cover, title: track.song.title, side: television ? 76 : 46)
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: track.song.title).font(.headline)
            Text(verbatim: track.artists).font(.subheadline).opacity(0.7)
          }.lineLimit(1)
          Spacer(minLength: 0)
          if wide {
            OutputLabel(track: track).frame(maxWidth: television ? 560 : 310, alignment: .trailing)
          }
          Label(
            track.playing ? "Now playing" : "Paused",
            systemImage: track.playing ? "waveform" : "pause.fill"
          )
          .labelStyle(.titleAndIcon).font(television ? .headline : .subheadline.weight(.semibold))
          .fixedSize().foregroundStyle(brass)
          Image(systemName: "chevron.up").font(.footnote).foregroundStyle(brass)
        }
        .padding(.vertical, jacketInset)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.outlineStyle()
        .accessibilityLabel(
          "Now playing, " + track.song.title + ", " + track.artists + ", " + track.outputLabel)
      if let resume {
        Button(action: resume) {
          Image(systemName: "play.fill").frame(
            width: television ? 70 : 44, height: television ? 70 : 44
          )
          .background(.white.opacity(0.15), in: Circle())
        }
        #if os(macOS)
          .transportStyle()
        #else
          .tabStyle()
        #endif
        .accessibilityLabel("Resume").help("Resume playback")
      }
    }
    .padding(.horizontal, television ? 54 : wide ? 46 : 18).padding(
      .vertical, television ? 9 : 10 - jacketInset
    )
    .background(Color(pigment: 0x151310).ignoresSafeArea(edges: [.horizontal, .bottom]))
    .overlay(alignment: .top) { Divider() }
  }
}
