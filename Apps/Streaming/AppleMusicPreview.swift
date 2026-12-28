#if AKSARA_APPLE_MUSIC && DEBUG && (targetEnvironment(simulator) || REHEARSAL)
  import AksaraKit
  import AksaraServices
  import Foundation
  import MusicKit

  /// Exercises the real source selector and command pipeline, with no account,
  /// catalog requests or audio. Only available in explicit silent previews.
  @MainActor final class SilentMusic: ApplePlayback {
    var authorization: MusicAuthorization.Status =
      previewArguments.contains("--apple-denied") ? .denied : .authorized
    func requestAccess() async -> MusicAuthorization.Status { authorization }
    private let titles = [
      "Homeward", "Quiet Crossing", "Salt Air", "City on Glass", "Late Bloom", "First Light",
      "Beneath the Jetty", "West of Here", "Marble Hour", "Tangerine", "Daytime Moon", "Beacon",
    ]
    private var index: Int?
    private var album = ""
    private var started: Micros = 0
    private var position: Micros = 0
    private var playing = false
    private var shuffle = false
    private var mode = PlaybackCommand.RepeatMode.off

    init() {
      if previewArguments.contains("--apple-playing") {
        index = 1
        album = "Harbour"
        started = uptime()
        playing = true
      }
    }

    private func item(_ i: Int, _ shelf: Shelf = .songs) -> Release {
      let name = titles[i % titles.count]
      return Release(
        appleMusicID: String(i), name: shelf == .playlists ? name + " Mix" : name,
        detail: ["Juniper", "Quiet Houses", "Paper Kite"][i % 3],
        cover: nil, shelf: shelf, duration: 186)
    }

    func page(_ shelf: Shelf, parent: Release?, offset: Int, catalog: String?) async throws
      -> LibraryPage
    {
      try await Task.sleep(for: .milliseconds(60))
      if previewArguments.contains("--apple-library-error") { throw MusicProblem.library }
      let rows = (0..<titles.count).map { item($0, shelf) }
        .filter { row in catalog.map { row.name.localizedStandardContains($0) } ?? true }
      let slice = rows.dropFirst(offset).prefix(8)
      return LibraryPage(
        entries: Array(slice), next: slice.endIndex < rows.count ? slice.endIndex : nil)
    }

    func start(_ item: Release, parent: Release?) async throws {
      try await Task.sleep(for: .milliseconds(180))
      if previewArguments.contains("--apple-unavailable") { throw MusicProblem.subscription }
      index = item.shelf == .songs ? Int(item.id.dropFirst(6)) : 0
      album = parent?.name ?? item.name
      position = 0
      started = uptime()
      playing = true
    }

    func perform(_ action: PlaybackCommand, for song: Recording) async throws {
      guard let i = index else { throw MusicProblem.changed }
      let now = uptime()
      if playing { position += now - started }
      started = now
      switch action {
      case .next:
        index = (i + 1) % titles.count
        position = 0
      case .previous:
        index = (i + titles.count - 1) % titles.count
        position = 0
      case .play: playing = true
      case .pause: playing = false
      case .seek(let target): position = target
      case .shuffle(let enabled): shuffle = enabled
      case .repeatMode(let next): mode = next
      }
    }

    func sample(at now: Micros) -> PlayingTrack? {
      guard let index else { return nil }
      return PlayingTrack(
        appleMusic: item(index), album: album, playing: playing,
        seconds: Double(position + (playing ? now - started : 0)) / 1e6,
        sampled: now, shuffle: shuffle, repeatMode: mode)
    }

    func leave() { index = nil }
  }
#endif
