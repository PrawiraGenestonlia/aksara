#if AKSARA_APPLE_MUSIC
import AksaraKit
import AksaraServices
import Foundation
import MusicKit

/// Only this boundary touches the system music player or requests library access.
@MainActor protocol ApplePlayback: AnyObject {
  var authorization: MusicAuthorization.Status { get }
  func requestAccess() async -> MusicAuthorization.Status
  func page(_ shelf: Shelf, parent: Release?, offset: Int, catalog: String?) async throws
    -> LibraryPage
  func start(_ item: Release, parent: Release?) async throws
  func perform(_ action: PlaybackCommand, for song: Recording) async throws
  func sample(at now: Micros) -> PlayingTrack?
  func leave()
}

enum MusicProblem: LocalizedError {
  static func explain(_ error: Error, fallback: Self) -> Self {
    if let issue = error as? Self { return issue }
    switch error as? MusicTokenRequestError {
    case .developerTokenRequestFailed: return .setup
    case .permissionDenied, .userTokenRevoked: return .access
    case .privacyAcknowledgementRequired, .userNotSignedIn: return .account
    default: return fallback
    }
  }

  case unavailable, changed, subscription, access, catalog, library, playback, setup, account
  var errorDescription: String? {
    switch self {
    case .setup:
      "Apple Music isn’t set up for this build. Enable MusicKit for this app in the Apple Developer portal."
    case .account: "Sign in to Apple Music on this device, then try again."
    case .unavailable: "This item isn’t available to play. Choose another record."
    case .changed: "The track changed. Try again on the current track."
    case .subscription:
      "Playing from the Apple Music catalog requires an active subscription. You can still play purchased or synced songs in your library."
    case .access: "Allow access to Media & Apple Music in Settings, then try again."
    case .catalog: "Couldn’t reach the Apple Music catalog. Check your connection and try again."
    case .library:
      "Couldn’t open your music library. Check that you’re signed in to Music, then try again."
    case .playback:
      "Apple Music couldn’t play this selection. Check that it plays in Music and try again."
    }
  }
}

@MainActor final class AppleMusicClient: ApplePlayback {
  #if os(macOS)
    private typealias NativePlayer = ApplicationMusicPlayer
  #else
    private typealias NativePlayer = SystemMusicPlayer
  #endif
  var authorization: MusicAuthorization.Status { MusicAuthorization.currentStatus }
  func requestAccess() async -> MusicAuthorization.Status { await MusicAuthorization.request() }

  // Keep the native objects for queue construction. IDs alone do not tell
  // MusicKit which copy of a track in a playlist the listener selected.
  private var albums: [String: Album] = [:]
  private var playlists: [String: Playlist] = [:]
  private var songs: [String: Song] = [:]
  private var catalogIDs = Set<String>()
  private var songOrder: [String] = []
  private var entries: [String: Playlist.Entry] = [:]
  private var nextEntries: MusicItemCollection<Playlist.Entry>?
  private var nextTracks: MusicItemCollection<Track>?
  private var detailID: String?
  private var detailOffset = 0

  func leave() {
    #if os(macOS)
      if authorization == .authorized && NativePlayer.shared.state.playbackStatus == .playing {
        NativePlayer.shared.pause()
      }
    #endif
    albums.removeAll()
    playlists.removeAll()
    songs.removeAll()
    catalogIDs.removeAll()
    songOrder.removeAll()
    clearDetail()
  }

  private func clearDetail() {
    entries.removeAll()
    nextEntries = nil
    nextTracks = nil
    detailID = nil
    detailOffset = 0
  }

  private func release(_ song: Song, entry: String? = nil) -> Release {
    let record = Release(
      appleMusicID: song.id.rawValue, name: song.title, detail: song.artistName,
      cover: song.artwork?.url(width: 720, height: 720), shelf: .songs,
      duration: song.duration, playlistEntryID: entry)
    songs[record.id] = song
    return record
  }

  private func album(_ album: Album) -> Release {
    let record = Release(
      appleMusicID: album.id.rawValue, name: album.title, detail: album.artistName,
      cover: album.artwork?.url(width: 720, height: 720), shelf: .albums)
    albums[record.id] = album
    return record
  }

  private func playlist(_ list: Playlist) -> Release {
    let record = Release(
      appleMusicID: list.id.rawValue, name: list.name, detail: list.curatorName ?? "Apple Music",
      cover: list.artwork?.url(width: 720, height: 720), shelf: .playlists)
    playlists[record.id] = list
    return record
  }

  private func saved<Item: MusicLibraryRequestable>(
    _ type: Item.Type, offset: Int, limit: Int
  ) async throws -> MusicItemCollection<Item> {
    var request = MusicLibraryRequest<Item>()
    request.limit = limit
    request.offset = offset
    return try await request.response().items
  }

  func page(_ shelf: Shelf, parent: Release?, offset: Int, catalog: String?) async throws
    -> LibraryPage
  {
    guard authorization == .authorized else { throw MusicProblem.access }
    guard offset >= 0 else { throw MusicProblem.unavailable }
    do {
      if let parent { return try await detail(parent, offset: offset) }
      let limit = catalog == nil ? 30 : 25
      let records: [Release]
      if let catalog {
        let type: any MusicCatalogSearchable.Type =
          switch shelf {
          case .songs: Song.self
          case .albums: Album.self
          case .playlists: Playlist.self
          }
        var request = MusicCatalogSearchRequest(term: catalog, types: [type])
        request.limit = limit
        request.offset = offset
        let response = try await request.response()
        try Task.checkCancellation()
        switch shelf {
        case .songs: records = response.songs.map { release($0) }
        case .albums: records = response.albums.map { album($0) }
        case .playlists: records = response.playlists.map { playlist($0) }
        }
        catalogIDs.formUnion(records.map(\.uri))
      } else {
        switch shelf {
        case .songs:
          let batch = try await saved(Song.self, offset: offset, limit: limit)
          try Task.checkCancellation()
          records = batch.map { release($0) }
        case .albums:
          let batch = try await saved(Album.self, offset: offset, limit: limit)
          try Task.checkCancellation()
          records = batch.map { album($0) }
        case .playlists:
          let batch = try await saved(Playlist.self, offset: offset, limit: limit)
          try Task.checkCancellation()
          records = batch.map { playlist($0) }
        }
        catalogIDs.subtract(records.map(\.uri))
      }
      if shelf == .songs {
        if offset == 0 { songOrder.removeAll(keepingCapacity: true) }
        songOrder.append(contentsOf: records.map(\.id))
      }
      return LibraryPage(entries: records, next: records.count == limit ? offset + limit : nil)
    } catch {
      try Task.checkCancellation()
      throw MusicProblem.explain(error, fallback: catalog == nil ? .library : .catalog)
    }
  }

  private func detail(_ parent: Release, offset: Int) async throws -> LibraryPage {
    let source: MusicPropertySource = catalogIDs.contains(parent.uri) ? .catalog : .library
    if offset == 0 {
      clearDetail()
    } else if parent.uri != detailID || offset != detailOffset {
      throw MusicProblem.changed
    }
    let records: [Release]
    let more: Bool
    let count: Int
    if let list = playlists[parent.id], parent.shelf == .playlists {
      let batch: MusicItemCollection<Playlist.Entry>?
      if offset == 0 {
        let full = try await list.with(.entries, preferredSource: source)
        try Task.checkCancellation()
        playlists[parent.id] = full
        batch = full.entries
      } else {
        batch = try await nextEntries?.nextBatch(limit: 50)
      }
      try Task.checkCancellation()
      nextEntries = batch
      count = batch?.count ?? 0
      more = batch?.hasNextBatch == true
      records =
        batch?.compactMap { entry in
          guard case .song(let song) = entry.item else { return nil }
          entries[entry.id.rawValue] = entry
          return release(song, entry: entry.id.rawValue)
        } ?? []
    } else if let value = albums[parent.id], parent.shelf == .albums {
      let batch: MusicItemCollection<Track>?
      if offset == 0 {
        let full = try await value.with(.tracks, preferredSource: source)
        try Task.checkCancellation()
        albums[parent.id] = full
        batch = full.tracks
      } else {
        batch = try await nextTracks?.nextBatch(limit: 50)
      }
      try Task.checkCancellation()
      nextTracks = batch
      more = batch?.hasNextBatch == true
      count = batch?.count ?? 0
      records =
        batch?.compactMap { track in
          guard case .song(let song) = track else { return nil }
          return release(song)
        } ?? []
    } else {
      throw MusicProblem.unavailable
    }
    detailID = parent.uri
    detailOffset = offset + count
    return LibraryPage(entries: records, next: more && count > 0 ? detailOffset : nil)
  }

  func start(_ item: Release, parent: Release?) async throws {
    guard authorization == .authorized else { throw MusicProblem.access }
    if catalogIDs.contains((parent ?? item).uri) {
      let subscription = try await MusicSubscription.current
      guard subscription.canPlayCatalogContent else { throw MusicProblem.subscription }
    }
    try Task.checkCancellation()
    switch item.shelf {
    case .playlists:
      guard let list = playlists[item.id] else { throw MusicProblem.unavailable }
      NativePlayer.shared.queue = .init(for: [list])
    case .albums:
      guard let value = albums[item.id] else { throw MusicProblem.unavailable }
      NativePlayer.shared.queue = .init(for: [value])
    case .songs:
      guard let song = songs[item.id] else { throw MusicProblem.unavailable }
      if let parent {
        guard parent.uri == detailID else { throw MusicProblem.changed }
        if let key = item.playlistEntryID, let entry = entries[key], let list = playlists[parent.id]
        {
          NativePlayer.shared.queue = .init(playlist: list, startingAt: entry)
        } else if let value = albums[parent.id], parent.shelf == .albums {
          NativePlayer.shared.queue = .init(album: value, startingAt: .song(song))
        } else {
          throw MusicProblem.unavailable
        }
      } else {
        let queue = songOrder.contains(item.id) ? songOrder.compactMap { songs[$0] } : [song]
        NativePlayer.shared.queue = .init(for: queue, startingAt: song)
      }
    }
    try await NativePlayer.shared.play()
  }

  func perform(_ action: PlaybackCommand, for song: Recording) async throws {
    guard authorization == .authorized else { throw MusicProblem.access }
    guard case .song(let current) = NativePlayer.shared.queue.currentEntry?.item,
      song.id == "apple:" + current.id.rawValue
    else { throw MusicProblem.changed }
    switch action {
    case .play: try await NativePlayer.shared.play()
    case .pause: NativePlayer.shared.pause()
    case .next: try await NativePlayer.shared.skipToNextEntry()
    case .previous:
      if NativePlayer.shared.playbackTime > 3 {
        NativePlayer.shared.restartCurrentEntry()
      } else {
        try await NativePlayer.shared.skipToPreviousEntry()
      }
    case .seek(let time):
      NativePlayer.shared.playbackTime = Double(max(0, min(song.duration - 1, time))) / 1e6
    case .shuffle(let on): NativePlayer.shared.state.shuffleMode = on ? .songs : .off
    case .repeatMode(let mode):
      switch mode {
      case .off: NativePlayer.shared.state.repeatMode = MusicPlayer.RepeatMode.none
      case .context: NativePlayer.shared.state.repeatMode = .all
      case .track: NativePlayer.shared.state.repeatMode = .one
      }
    }
  }

  func sample(at now: Micros) -> PlayingTrack? {
    guard authorization == .authorized, NativePlayer.shared.state.playbackStatus != .stopped,
      case .song(let song) = NativePlayer.shared.queue.currentEntry?.item
    else { return nil }
    let mode: PlaybackCommand.RepeatMode =
      switch NativePlayer.shared.state.repeatMode {
      case .one: .track
      case .all: .context
      default: .off
      }
    return PlayingTrack(
      appleMusic: release(song), album: song.albumTitle ?? "",
      playing: NativePlayer.shared.state.playbackStatus == .playing,
      seconds: NativePlayer.shared.playbackTime,
      sampled: now, shuffle: NativePlayer.shared.state.shuffleMode == .songs, repeatMode: mode)
  }
}

#if DEBUG && os(macOS)
  extension AppleMusicClient {
    /// Verify the signed App ID without printing a token or reading the library.
    /// Asking for system consent requires a separate explicit debug flag.
    static func checkService() async {
      if CommandLine.arguments.contains("--request-music-access"),
        MusicAuthorization.currentStatus == .notDetermined
      {
        _ = await MusicAuthorization.request()
      }
      guard MusicAuthorization.currentStatus == .authorized else {
        print("MusicKit service check requires Media & Apple Music permission")
        exit(2)
      }
      do {
        let ready =
          try await DefaultMusicTokenProvider().developerToken(options: [.ignoreCache]).isEmpty
          == false
        print(ready ? "MusicKit service available" : "MusicKit service unavailable")
        exit(ready ? 0 : 1)
      } catch {
        print(
          "MusicKit service check failed",
          (error as? MusicTokenRequestError)?.rawValue ?? "unavailable")
        exit(1)
      }
    }
  }
#endif
#endif
