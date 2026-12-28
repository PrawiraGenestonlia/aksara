import AksaraKit
import AksaraServices
import SwiftUI

#if !AKSARA_APPLE_MUSIC
  // An off build never constructs the native player or asks MusicKit for access,
  // even when updating an installation that previously selected Apple Music.
  typealias ListeningSession = SpotifySession
  extension SpotifySession {
    static func application() -> SpotifySession {
      UserDefaults.standard.removeObject(forKey: "musicSource")
      #if os(iOS)
        return .phone
      #else
        return SpotifySession()
      #endif
    }
    var spotify: SpotifySession { self }
    var source: MusicSource { .spotify }
    var isApple: Bool { false }
    var requesting: Bool { false }
    func library(_ shelf: Shelf, parent: Release?, offset: Int, catalog: String?) async throws
      -> LibraryPage
    {
      guard catalog == nil, parent?.source != .appleMusic else { throw CancellationError() }
      return try await library(shelf, parent: parent, offset: offset)
    }
  }
#else
  import MusicKit

  /// The shelf, stage, transport, projection and mini player follow one source.
  /// Spotify keeps its own Keychain, device picker and CarPlay state.
  @MainActor @Observable final class ListeningSession {
    static func application() -> ListeningSession {
      #if os(iOS)
        let spotify = SpotifySession.phone
      #else
        let spotify = SpotifySession()
      #endif
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if previewArguments.contains("--apple-proof") || previewArguments.contains("--proof") {
          return ListeningSession(spotify: spotify, music: SilentMusic())
        }
      #endif
      return ListeningSession(spotify: spotify)
    }

    let spotify: SpotifySession
    private let music: any ApplePlayback
    private(set) var source: MusicSource
    private(set) var requesting = false
    private(set) var accessMessage: String?
    private var active = false
    private var generation = 0
    private var sampler: Task<Void, Never>?
    private var command: Task<Void, Never>?
    private var nativeSequence = PlaybackSequence()
    private var nativeRecent: [Release] = []
    private var nativeFeedback: String?
    private var nativeStarted = 0
    private var nativeSending = false
    private var grant = false
    private var appleLyrics = true
    private var saved: UserDefaults?
    #if os(macOS)
      private var windows = Set<String>()
    #endif
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      var proof: Bool { !isApple && spotify.proof }
    #endif

    init(
      spotify: SpotifySession, music: any ApplePlayback = AppleMusicClient(),
      defaults: UserDefaults? = .standard
    ) {
      self.spotify = spotify
      self.music = music
      saved = defaults
      source = .spotify
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if previewArguments.contains("--proof") || previewArguments.contains("--apple-proof") {
          saved = nil
          if previewArguments.contains("--apple-proof") {
            source = .appleMusic
            grant = music.authorization == .authorized
          }
          return
        }
      #endif
      appleLyrics = defaults?.object(forKey: "appleMusicLyrics") as? Bool ?? true
      if defaults?.string(forKey: "musicSource") == MusicSource.appleMusic.rawValue {
        if music.authorization == .authorized {
          source = .appleMusic
          grant = true
        } else {
          accessMessage = MusicProblem.access.localizedDescription
          defaults?.removeObject(forKey: "musicSource")
        }
      }
    }

    var isApple: Bool { source == .appleMusic }
    var connected: Bool { isApple ? grant : spotify.connected }
    var hasLibrary: Bool { isApple ? grant : spotify.hasLibrary }
    var canControl: Bool { isApple ? grant : spotify.canControl }
    var lyricsEnabled: Bool { isApple ? appleLyrics : spotify.lyricsEnabled }
    func enableLyrics(_ enabled: Bool) {
      guard isApple else {
        spotify.enableLyrics(enabled)
        return
      }
      appleLyrics = enabled
      saved?.set(enabled, forKey: "appleMusicLyrics")
      if !enabled { Task { await LyricsLibrary.shared.clear() } }
    }
    var checking: Bool { !isApple && spotify.checking }
    var sequence: PlaybackSequence { isApple ? nativeSequence : spotify.sequence }
    var track: PlayingTrack? { sequence.track }
    var sending: Bool { isApple ? nativeSending : spotify.sending }
    var changing: Bool { sequence.waiting || sequence.interrupted }
    var queuedSkip: PlaybackCommand? { isApple ? nil : spotify.queuedSkip }
    var started: Int { isApple ? nativeStarted : spotify.started }
    var recent: [Release] { isApple ? nativeRecent : spotify.recent }
    var message: String { isApple ? "Choose a record to play" : spotify.message }
    var feedback: String? {
      get { isApple ? nativeFeedback : spotify.feedback }
      set { if isApple { nativeFeedback = newValue } else { spotify.feedback = newValue } }
    }

    func chooseAppleMusic() async {
      guard !requesting, !spotify.busy, !isApple, !sending else { return }
      requesting = true
      accessMessage = nil
      defer { requesting = false }
      let status =
        music.authorization == .notDetermined ? await music.requestAccess() : music.authorization
      guard !Task.isCancelled else { return }
      guard status == .authorized else {
        accessMessage =
          status == .restricted
          ? "Music access is restricted on this device." : MusicProblem.access.localizedDescription
        return
      }
      #if !os(tvOS)
        StageOutput.shared.clear()
      #endif
      spotify.closeOutputs()
      spotify.feedback = nil
      #if os(macOS)
        for window in windows { spotify.visible(window, false) }
      #endif
      spotify.setActive(false)
      generation += 1
      grant = true
      source = .appleMusic
      saved?.set(source.rawValue, forKey: "musicSource")
      if active { observe() }
    }

    func chooseSpotify() {
      guard isApple else { return }
      #if !os(tvOS)
        StageOutput.shared.clear()
      #endif
      generation += 1
      sampler?.cancel()
      command?.cancel()
      nativeSending = false
      nativeSequence = PlaybackSequence()
      nativeRecent.removeAll()
      nativeFeedback = nil
      grant = false
      music.leave()
      source = .spotify
      saved?.removeObject(forKey: "musicSource")
      #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
        if spotify.proof {
          if !previewArguments.contains("--welcome") { spotify.preview() }
          return
        }
      #endif
      #if os(macOS)
        for window in windows { spotify.visible(window, true) }
      #else
        spotify.setActive(active)
      #endif
    }

    #if os(macOS)
      func visible(_ name: String, _ shown: Bool) {
        if shown { windows.insert(name) } else { windows.remove(name) }
        if !isApple {
          active = !windows.isEmpty
          spotify.visible(name, shown)
        } else if active != !windows.isEmpty {
          setActive(!windows.isEmpty)
        }
      }
    #endif

    func setActive(_ value: Bool) {
      active = value
      guard isApple else {
        spotify.setActive(value)
        return
      }
      if value { observe() } else { sampler?.cancel() }
    }

    private func observe() {
      sampler?.cancel()
      guard refresh() else { return }
      // The source clock is local. Only sample while a surface is visible.
      sampler = Task { [weak self] in
        while !Task.isCancelled {
          do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
          guard self?.refresh() == true else { return }
        }
      }
    }

    @discardableResult private func refresh() -> Bool {
      guard isApple, active else { return false }
      guard music.authorization == .authorized else {
        accessMessage = MusicProblem.access.localizedDescription
        chooseSpotify()
        return false
      }
      guard !nativeSending else { return true }
      let now = uptime()
      guard let sample = music.sample(at: now) else {
        _ = nativeSequence.transient(at: now)
        return true
      }
      if nativeSequence.accept(sample, sent: now, now: now),
        sample.playing, nativeRecent.first?.id != sample.song.id
      {
        nativeRecent.removeAll { $0.id == sample.song.id }
        nativeRecent.insert(Release(sample), at: 0)
        if nativeRecent.count > 12 { nativeRecent.removeLast() }
      }
      return true
    }

    func library(_ shelf: Shelf, parent: Release?, offset: Int, catalog: String? = nil) async throws
      -> LibraryPage
    {
      let epoch = generation
      guard parent == nil || parent?.source == source else { throw CancellationError() }
      let page: LibraryPage
      if isApple {
        page = try await music.page(shelf, parent: parent, offset: offset, catalog: catalog)
      } else {
        guard catalog == nil else { throw CancellationError() }
        page = try await spotify.library(shelf, parent: parent, offset: offset)
      }
      try Task.checkCancellation()
      guard generation == epoch else { throw CancellationError() }
      return page
    }

    func play(_ item: Release, parent: Release?) {
      guard item.source == source, parent == nil || parent?.source == source else { return }
      guard isApple else {
        spotify.play(item, parent: parent)
        return
      }
      run(selection: item) { [music] in try await music.start(item, parent: parent) }
    }

    func send(_ action: PlaybackCommand, song: Recording) {
      guard sequence.snapshot?.song == song else { return }
      guard isApple else {
        spotify.send(action, song: song)
        return
      }
      guard track?.allows(action) == true else { return }
      run(action: action) { [music] in try await music.perform(action, for: song) }
    }

    private func run(
      selection: Release? = nil, action: PlaybackCommand? = nil,
      operation: @escaping @MainActor () async throws -> Void
    ) {
      guard grant, !nativeSending else { return }
      let epoch = generation
      nativeSending = true
      nativeFeedback = nil
      let previous = nativeSequence.snapshot?.song
      if selection != nil || action == .next || action == .previous {
        nativeSequence.begin(
          at: uptime(), backwards: action == .previous,
          fromShelf: selection != nil, sleeve: selection?.name)
      }
      command = Task {
        do {
          try Task.checkCancellation()
          try await operation()
          try Task.checkCancellation()
          guard epoch == generation else { return }
          // MusicKit can keep the old queue entry for a few frames after play().
          // Never publish the outgoing track as a newly selected record.
          if nativeSequence.waiting {
            for _ in 0..<24 {
              if let entry = music.sample(at: uptime()),
                entry.song != previous || action == .previous || entry.song.id == selection?.id
                  || (entry.position(at: uptime()) ?? .max) < 1_000_000
              {
                break
              }
              try await Task.sleep(for: .milliseconds(80))
            }
          }
          guard epoch == generation else { return }
          nativeSending = false
          if selection != nil { nativeStarted += 1 }
          refresh()
          if selection != nil && nativeSequence.snapshot == nil {
            nativeSequence.cancel()
            nativeFeedback = MusicProblem.playback.localizedDescription
          }
        } catch {
          guard epoch == generation else { return }
          nativeSending = false
          nativeSequence.cancel()
          nativeFeedback = MusicProblem.explain(error, fallback: .playback).localizedDescription
          refresh()
        }
      }
    }
  }
#endif
