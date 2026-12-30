import AksaraKit
import Foundation

/// Only title, artist, album and duration enter the query. No source IDs or credentials.
public actor LyricsLibrary {
  public static let shared = LyricsLibrary()
  public struct Result: Sendable {
    public let text: String
    public let score: Score?
  }

  public enum Failure: LocalizedError, Equatable {
    case invalid, busy, missing, mismatch, instrumental, malformed, unavailable
    case limited(Int)
    public var errorDescription: String? {
      switch self {
      case .invalid: "Check the LRCLIB app ID and track duration."
      case .busy: "A lookup is already in progress."
      case .missing: "No lyrics found. Check the title, artist and album."
      case .mismatch: "The result appears to be a different recording. Check the song details."
      case .instrumental: "LRCLIB lists this track as instrumental."
      case .malformed: "LRCLIB returned no usable lyrics."
      case .unavailable: "LRCLIB is unavailable. Check your connection and try again."
      case .limited(let seconds): "LRCLIB is busy. Try again in \(seconds) seconds."
      }
    }
  }

  struct Reply: Sendable {
    let status: Int
    var data = Data()
    var retryAfter: Int?
  }
  typealias Transport = @Sendable (URLRequest) async throws -> Reply
  private let send: Transport
  private let missLifetime: Duration
  // One recording can miss on both the exact and search endpoints.
  private var misses: [URL: ContinuousClock.Instant] = [:]
  private var nextRequest = ContinuousClock.now
  private var busy = false

  init(missLifetime: Duration = .seconds(30), send: @escaping Transport = fetch) {
    self.missLifetime = missLifetime
    self.send = send
  }
  #if DEBUG
    /// Inject a local HTTP response while exercising the production request,
    /// match, import and cancellation paths in simulator UI tests.
    public static func simulated(
      delay: Duration = .milliseconds(120),
      _ response: @escaping @Sendable (URLRequest) throws -> Data
    )
      -> LyricsLibrary
    {
      LyricsLibrary { request in
        try await Task.sleep(for: delay)
        return try Reply(status: 200, data: response(request))
      }
    }
  #endif
  public func clear() { misses.removeAll() }

  private func rememberMiss(_ url: URL) {
    if misses.count >= 6, let oldest = misses.min(by: { $0.value < $1.value }) {
      misses[oldest.key] = nil
    }
    misses[url] = .now + missLifetime
  }

  static func request(_ song: Recording, appID: String, version: String) throws -> URLRequest {
    guard (8...128).contains(appID.utf8.count),
      appID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
      !Recording.key(song.title).isEmpty, !Recording.key(song.artist).isEmpty,
      [song.title, song.artist, song.album].allSatisfy({ $0.utf8.count <= 1024 }),
      (1_000_000...3_600_000_000).contains(song.duration)
    else { throw Failure.invalid }
    var url = URLComponents(string: "https://lrclib.net/api/get")!
    var fields = [
      URLQueryItem(name: "track_name", value: song.title),
      URLQueryItem(name: "artist_name", value: song.artist),
    ]
    if !song.album.isEmpty { fields.append(.init(name: "album_name", value: song.album)) }
    fields.append(.init(name: "duration", value: String(Double(song.duration) / 1e6)))
    url.queryItems = fields
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let endpoint = url.url else { throw Failure.invalid }
    var request = URLRequest(url: endpoint, timeoutInterval: 15)
    request.setValue(appID, forHTTPHeaderField: "Lrclib-App-Id")
    request.setValue(
      "Aksara v\(version) (https://lrclib.net/developers/authorizations/\(appID))",
      forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  public func lookup(_ song: Recording, appID: String, credits: String? = nil) async throws
    -> Result
  {
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    let request = try Self.request(song, appID: appID, version: version)
    var plain: Result?
    var miss = Failure.missing
    do {
      let data = try await response(for: request)
      do {
        let exact = try Self.match(data, to: song)
        if exact.score != nil { return exact }
        plain = exact
      } catch let error as Failure where error == .mismatch || error == .malformed {
        miss = error
      }
    } catch Failure.missing {}
    // Keep a plain match available for reading. Never broaden an instrumental,
    // rate-limit, permission failure, cancelled request or transport error.
    let matcher = LyricMatch(song, credits: credits)
    do {
      for query in matcher.queries {
        let rows = try await search(query, using: request)
        try Task.checkCancellation()
        do {
          if let found = try Self.bestTimed(rows, for: song, matcher: matcher) { return found }
        } catch Failure.mismatch {
          // A query without a guest or film credit can find the original
          // single even when the first search only returned conflicting edits.
          miss = .mismatch
        }
      }
    } catch {
      try Task.checkCancellation()
      if let plain { return plain }
      throw error
    }
    if let plain { return plain }
    throw miss
  }

  /// Keep manual-only options available, behind plausible recordings. Sort
  /// with the player's actual duration. Rounding is only for the UI.
  private static func ranked(_ rows: [Record], for song: Recording, matcher: LyricMatch)
    -> [(row: Record, rank: LyricMatch.Rank?)]
  {
    let candidates = rows.map { row in
      let item = Recording(
        title: row.trackName, artist: row.artistName, album: row.albumName ?? "",
        duration: Micros((row.duration * 1e6).rounded()))
      return (row: row, rank: matcher.rank(item), distance: abs(item.duration - song.duration))
    }
    return candidates.sorted { a, b in
      switch (a.rank, b.rank) {
      case (.some(let lhs), .some(let rhs)) where lhs != rhs: return lhs > rhs
      case (.some, .none): return true
      case (.none, .some): return false
      default: return a.distance < b.distance
      }
    }.map { ($0.row, $0.rank) }
  }

  private static func bestTimed(_ rows: [Record], for song: Recording, matcher: LyricMatch) throws
    -> Result?
  {
    // Finish the strongest group before deciding. The first two rows may
    // disagree even when several other releases share the same timing.
    var matches = [TimedMatch]()
    for (row, rank) in ranked(rows, for: song, matcher: matcher) {
      guard let rank else { break }
      try Task.checkCancellation()
      if let best = matches.first, !best.rank.outsideTolerance && best.rank != rank { break }
      guard let id = row.id, let result = try? decode(row, duration: song.duration),
        let timing = result.score
      else { continue }
      matches.append(
        TimedMatch(
          id: id, rank: rank, result: result, cues: timing.cues,
          duration: Micros((row.duration * 1e6).rounded()),
          single: LyricMatch.albumKey(row.albumName ?? "") == LyricMatch.albumKey(row.trackName)))
    }
    guard let best = matches.first else { return nil }
    if matches.count == 1 {
      guard best.rank.acceptsAlone(for: song.duration, cues: best.cues) else {
        throw Failure.mismatch
      }
      return best.result
    }
    return try TimedMatch.choose(matches)
  }

  private struct TimedMatch {
    let id: Int
    let rank: LyricMatch.Rank
    let result: Result
    let cues: [Cue]
    let duration: Micros
    let single: Bool

    // Compare line starts, not rendered cues. Typographic edits, additional
    // word marks and small timestamp corrections don't make a new recording.
    func agrees(with other: Self) -> Bool {
      guard abs(duration - other.duration) <= Recording.durationTolerance else { return false }
      let required = (max(cues.count, other.cues.count) * 4 + 4) / 5
      var i = 0
      var j = 0
      var shared = 0
      while i < cues.count && j < other.cues.count {
        let delta = cues[i].start - other.cues[j].start
        if abs(delta) <= 350_000 && cues[i].motif == other.cues[j].motif {
          shared += 1
          i += 1
          j += 1
        } else if delta < 0 {
          i += 1
        } else {
          j += 1
        }
      }
      return shared >= required && (!rank.outsideTolerance || shared >= 2)
    }

    static func choose(_ matches: [Self]) throws -> Result {
      var support = matches.indices.map { Set([$0]) }
      for i in matches.indices {
        try Task.checkCancellation()
        for j in 0..<i where matches[i].agrees(with: matches[j]) {
          support[i].insert(j)
          support[j].insert(i)
        }
      }
      let most = support.map(\.count).max() ?? 0
      let leaders = matches.indices.filter { support[$0].count == most }
      guard let first = leaders.first else { throw Failure.mismatch }
      var finalists = leaders.map { matches[$0] }
      // Two agreeing releases beat two unrelated outliers. If two different
      // clocks have equal support, the search order mustn't break that tie.
      if most == 1 || !leaders.allSatisfy({ support[$0].isSuperset(of: leaders) }) {
        // A matching single can disambiguate otherwise equal compilations.
        // Never use this shortcut to widen the duration window.
        if matches[first].rank.outsideTolerance { throw Failure.mismatch }
        finalists = finalists.filter(\.single)
        guard finalists.count == 1 else { throw Failure.mismatch }
      }
      // Prefer real word timing, then the single. The stable catalog ID only
      // breaks ties between equivalent clocks, never two competing versions.
      let selected = finalists.max { a, b in
        if a.rank != b.rank { return a.rank < b.rank }
        let wordsA = a.cues.contains { !$0.spans.isEmpty }
        let wordsB = b.cues.contains { !$0.spans.isEmpty }
        if wordsA != wordsB { return !wordsA }
        if a.single != b.single { return !a.single }
        return a.id > b.id
      }
      guard let selected else { throw Failure.mismatch }
      return selected.result
    }
  }

  public struct Alternative: Identifiable, Sendable {
    public let id: Int
    public let name, artist, album: String
    public let seconds: Int
    public let result: Result
  }

  /// Automatic and manual matches share the same request and response limits.
  private func search(_ query: LyricMatch.Query, using exact: URLRequest) async throws -> [Record] {
    var request = exact
    guard let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { throw Failure.invalid }
    parts.path = "/api/search"
    parts.queryItems = [
      URLQueryItem(name: "track_name", value: query.title),
      URLQueryItem(name: "artist_name", value: query.artist),
    ]
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    guard let endpoint = parts.url else { throw Failure.invalid }
    request.url = endpoint
    let data: Data
    do { data = try await response(for: request) } catch Failure.missing { return [] }
    guard data.count <= 4_194_304,
      let records = try? JSONDecoder().decode([SearchRow].self, from: data)
    else { throw Failure.malformed }
    if records.isEmpty { rememberMiss(endpoint) }
    var seen = Set<Int>()
    return records.prefix(30).compactMap { item in
      guard let row = item.record, let id = row.id, !row.instrumental,
        (1...86400).contains(row.duration), row.trackName.utf8.count <= 1024,
        row.artistName.utf8.count <= 1024, (row.albumName?.utf8.count ?? 0) <= 1024,
        seen.insert(id).inserted
      else { return nil }
      return row
    }
  }

  private struct SearchRow: Decodable {
    let record: Record?
    init(from decoder: any Decoder) { record = try? Record(from: decoder) }
  }

  public func alternatives(_ song: Recording, appID: String, credits: String? = nil) async throws
    -> [Alternative]
  {
    let request = try Self.request(song, appID: appID, version: "1.0")
    let matcher = LyricMatch(song, credits: credits)
    for query in matcher.queries {
      let rows = try await search(query, using: request)
      var items = [Alternative]()
      for (row, _) in Self.ranked(rows, for: song, matcher: matcher) {
        try Task.checkCancellation()
        guard let id = row.id,
          let result = try? Self.decode(row, duration: song.duration), result.score != nil
        else { continue }
        items.append(
          Alternative(
            id: id, name: row.trackName, artist: row.artistName, album: row.albumName ?? "",
            seconds: Int(row.duration.rounded()), result: result))
      }
      if !items.isEmpty { return items }
    }
    return []
  }

  private func response(for request: URLRequest) async throws -> Data {
    // A rapid skip can mount the new track before the cancelled request unwinds.
    for _ in 0..<20 where busy { try await Task.sleep(for: .milliseconds(50)) }
    try Task.checkCancellation()
    guard !busy else { throw Failure.busy }
    busy = true
    defer { busy = false }
    misses = misses.filter { $0.value > .now }
    if let url = request.url, misses[url] != nil { throw Failure.missing }
    for attempt in 0...1 {
      let wait = ContinuousClock.now.duration(to: nextRequest)
      if wait > .seconds(2) { throw Failure.limited(Int(wait.components.seconds) + 1) }
      if wait > .zero { try await Task.sleep(for: wait) }
      try Task.checkCancellation()
      let reply: Reply
      do { reply = try await send(request) } catch let failure as Failure {
        nextRequest = .now + .milliseconds(500)
        throw failure
      } catch {
        nextRequest = .now + .milliseconds(500)
        try Task.checkCancellation()
        throw Failure.unavailable
      }
      nextRequest = .now + .milliseconds(500)
      try Task.checkCancellation()
      switch reply.status {
      case 200: return reply.data
      case 404:
        if let url = request.url { rememberMiss(url) }
        throw Failure.missing
      case 429, 500...599:
        let delay = max(1, reply.retryAfter ?? (reply.status == 429 ? 60 : 1))
        nextRequest = .now + .seconds(delay)
        if delay > 2 { throw Failure.limited(delay) }
        if attempt == 1 { throw Failure.unavailable }
      case 400, 401: throw Failure.invalid
      default: throw Failure.unavailable
      }
    }
    throw Failure.unavailable
  }

  private struct Record: Decodable {
    let id: Int?
    let trackName, artistName: String
    let albumName, plainLyrics, syncedLyrics, lyricsfile: String?
    let duration: Double
    let instrumental: Bool
    let hasWordSync: Bool?
  }
  static func match(_ data: Data, to song: Recording) throws -> Result {
    guard data.count <= 4_194_304, let record = try? JSONDecoder().decode(Record.self, from: data),
      (0...86400).contains(record.duration)
    else { throw Failure.malformed }
    // Some releases repeat the duo name and each member in the credits. Accept
    // those duplicates only when the lead credit matches and every extra credit
    // is already named in it. Album, version, title and duration remain strict.
    let credits = record.artistName.split { ",;\u{0}".contains($0) }.map {
      Recording.key(String($0))
    }
    let lead = Recording.key(song.artist)
    let members = Set(lead.components(separatedBy: " & ") + [lead])
    let sameLineup = credits.first == lead && credits.allSatisfy { members.contains($0) }
    let candidate = Recording(
      title: record.trackName, artist: sameLineup ? song.artist : record.artistName,
      album: record.albumName ?? "",
      duration: Micros((record.duration * 1e6).rounded()))
    guard Recording.key(song.title) == Recording.key(candidate.title),
      Recording.key(song.artist) == Recording.key(candidate.artist),
      song.album.isEmpty || Recording.key(song.album) == Recording.key(candidate.album),
      song.rank(candidate) != nil
    else { throw Failure.mismatch }
    guard !record.instrumental else { throw Failure.instrumental }
    return try decode(record, duration: song.duration)
  }
  private static func decode(_ record: Record, duration: Micros) throws -> Result {
    var timing: Score?
    if record.hasWordSync == true, let words = record.lyricsfile,
      let score = try? Importer.read(words, format: "yaml", duration: duration),
      score.cues.contains(where: { !$0.spans.isEmpty })
    {
      timing = score
    }
    if timing == nil, let lines = record.syncedLyrics {
      timing = try? Importer.read(lines, duration: duration)
    }
    if timing?.cues.allSatisfy({ Recording.key($0.text).isEmpty }) == true { timing = nil }
    var text = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if text.isEmpty { text = timing?.cues.map(\.text).joined(separator: "\n") ?? "" }
    guard !text.isEmpty, text.utf8.count <= 1_048_576,
      text.split(whereSeparator: \.isNewline).count <= 5000
    else { throw Failure.malformed }
    return Result(text: text, score: timing)
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }
  private static func fetch(_ request: URLRequest) async throws -> Reply {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForResource = 20
    let session = URLSession(
      configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw Failure.unavailable }
    guard http.statusCode == 200 else {
      return Reply(
        status: http.statusCode,
        retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
    }
    guard response.mimeType == "application/json", response.expectedContentLength <= 4_194_304
    else { throw Failure.malformed }
    var data = Data()
    for try await byte in bytes {
      guard data.count < 4_194_304 else { throw Failure.malformed }
      data.append(byte)
    }
    return Reply(status: 200, data: data)
  }
}
