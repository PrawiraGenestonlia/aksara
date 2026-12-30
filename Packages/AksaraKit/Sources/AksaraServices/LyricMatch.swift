import AksaraKit
import Foundation

/// Rank plausible releases. A duration outside the exact lookup window
/// always needs independent timing evidence from another search result.
struct LyricMatch {
  struct Query: Equatable {
    let title, artist: String
  }

  struct Rank: Equatable, Comparable {
    let release, exactAlbum, credit, guest, soundtrack: Bool
    let distance: Micros
    var needsConfirmation: Bool { distance > Recording.durationTolerance }

    static func < (a: Self, b: Self) -> Bool {
      if a.needsConfirmation != b.needsConfirmation { return a.needsConfirmation }
      if a.needsConfirmation && a.distance != b.distance { return a.distance > b.distance }
      if a.release != b.release { return !a.release }
      if a.exactAlbum != b.exactAlbum { return !a.exactAlbum }
      if a.credit != b.credit { return !a.credit }
      if a.guest != b.guest { return !a.guest }
      if a.distance != b.distance { return a.distance > b.distance }
      return a.soundtrack != b.soundtrack && !a.soundtrack
    }
  }

  private let song: Recording
  private let credits: [String]
  private let title: Title
  private let artist, name, album: String
  let queries: [Query]

  init(_ song: Recording, credits: String?) {
    self.song = song
    self.credits = Self.lineup(credits ?? song.artist)
    let original = Query(title: song.title, artist: song.artist)
    title = Title(song.title)
    name = Self.titleKey(title.base)
    album = Self.albumKey(song.album)
    let shorter = Query(title: title.base, artist: Self.lead(song.artist))
    artist = Self.key(shorter.artist)
    queries =
      original == shorter || title.base.isEmpty || artist.isEmpty
      ? [original] : [original, shorter]
  }

  private static func key(_ value: String) -> String {
    Recording.key(value)
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "“", with: "\"")
      .replacingOccurrences(of: "”", with: "\"")
      .replacingOccurrences(of: "–", with: "-")
      .replacingOccurrences(of: "—", with: "-")
  }

  static func albumKey(_ value: String) -> String {
    let label = key(value)
    for suffix in [" - ep", " - single"] where label.hasSuffix(suffix) {
      return titleKey(String(label.dropLast(suffix.count)))
    }
    return titleKey(label)
  }

  // Spotify often uses "Song - Acoustic" where a catalog has "Song
  // (Acoustic)". Compare every word, including the edition and remix name.
  private static func titleKey(_ value: String) -> String {
    let name = key(value).replacingOccurrences(of: " - ", with: " ")
    return Recording.key(name.split { "()[]".contains($0) }.joined(separator: " "))
  }

  // A film credit can be present on either release. Require a quoted name
  // and keep the name for comparison. Never erase arbitrary parentheses.
  private struct Title {
    let base: String
    let guest, soundtrack: String?

    init(_ raw: String) {
      let credit = Credit(raw)
      if let tag = credit.base.firstMatch(
        of: #/(?i)\s+(?:\(|\[|[-–—]\s+)from\s+["“‘']([^"“”()\[\]]+)["”’'][)\]]?$/#
      ), LyricMatch.editions(String(tag.1).lowercased()).isEmpty {
        let prefix = Credit(String(credit.base[..<tag.range.lowerBound]))
        if prefix.guest == nil || credit.guest == nil {
          base = prefix.base
          guest = prefix.guest ?? credit.guest
          soundtrack = LyricMatch.key(String(tag.1))
          return
        }
      }
      base = credit.base
      guest = credit.guest
      soundtrack = nil
    }
  }

  private struct Credit {
    let base: String
    let guest: String?
    init(_ raw: String) {
      let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      let pattern = #"(?i)\s+[\(\[]?(?:feat\.?|ft\.?|featuring)\s+[^\(\)\[\]]+[\)\]]?$"#
      guard let range = value.range(of: pattern, options: .regularExpression),
        LyricMatch.editions(LyricMatch.key(String(value[range]))).isEmpty
      else {
        base = value
        guest = nil
        return
      }
      base = String(value[..<range.lowerBound])
      let credit = String(value[range]).split(whereSeparator: \.isWhitespace).dropFirst()
        .joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ")]"))
      guest = LyricMatch.key(credit)
    }
  }

  private static func lead(_ value: String) -> String {
    let artist = Credit(value).base
    guard let separator = artist.firstIndex(where: { ",;\u{0}".contains($0) }) else {
      return artist
    }
    return artist[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // Accept different separators only when the complete, ordered lineup
  // matches. A band name containing an ampersand must retain both halves.
  private static func lineup(_ value: String) -> [String] {
    let name = Credit(key(value))
    let main = name.base.replacingOccurrences(of: " & ", with: ",")
    return main.split { ",;\u{0}".contains($0) }.map { key(String($0)) }
      + (name.guest.map { [$0] } ?? [])
  }

  private static func editions(_ value: String) -> Set<Substring> {
    let terms: Set<Substring> = [
      "live", "acoustic", "remix", "remixes", "mix", "edit", "instrumental", "unplugged",
      "karaoke", "cover", "demo", "session", "sessions", "alternate", "slowed", "sped",
      "nightcore", "rehearsal", "reprise", "concert", "现场", "現場",
    ]
    return Set(
      value.split(whereSeparator: { !$0.isLetter }).filter { terms.contains($0) }
        .map { $0 == "unplugged" ? "acoustic" : $0 })
  }

  private static func coverCollection(_ album: String) -> Bool {
    album.split(whereSeparator: { !$0.isLetter }).contains { $0 == "cover" || $0 == "covers" }
  }

  func rank(_ candidate: Recording) -> Rank? {
    let otherTitle = Title(candidate.title)
    guard !name.isEmpty, !artist.isEmpty, name == Self.titleKey(otherTitle.base) else { return nil }
    if let source = title.soundtrack, let other = otherTitle.soundtrack, source != other {
      return nil
    }
    let complete = title.guest == otherTitle.guest
    // A missing guest tag is common. A conflicting guest is a different version.
    if !complete, let guest = otherTitle.guest {
      guard title.guest == nil, credits.dropFirst().contains(guest) else { return nil }
    }
    let other = Self.albumKey(candidate.album)
    let release = !album.isEmpty && album == other
    // An acoustic collection is evidence against a studio track, but it
    // doesn't contradict a title that already says Acoustic on both sides.
    if album != other {
      var editions = Self.editions(album).union(Self.editions(other))
      // Some distributors rename a series of covers between releases. Only
      // when both albums identify covers can "sessions" describe the series.
      // Keep all performance markers (live, remix, acoustic, etc.) intact.
      if Self.coverCollection(album) && Self.coverCollection(other) {
        editions.subtract(["cover", "session", "sessions"])
      }
      if !editions.isEmpty {
        // Only use an explicit edition suffix as evidence. A title such as
        // "Live Forever" cannot turn a live album into a studio match.
        let label = Self.key(title.base)
        guard let suffix = label.firstMatch(of: #/(?: - |\s+[\(\[])[^()\[\]]+[)\]]?$/#),
          editions.isSubset(of: Self.editions(String(suffix.0)))
        else { return nil }
      }
    }
    let credited = Self.key(candidate.artist)
    let full = !credits.isEmpty && Self.lineup(credited) == credits
    let primary = credited == Self.key(song.artist)
    guard full || primary || credited == artist else { return nil }
    let difference = abs(candidate.duration - song.duration)
    // A comma can also be part of a band's name. Don't reduce it to an
    // unrelated artist on a different release.
    if !full && !primary && !release && !credits.dropFirst().contains(where: { $0 == title.guest })
    {
      return nil
    }
    if difference > Recording.durationTolerance {
      // Releases can differ in trailing silence. A single result is never
      // enough to relax the duration check, even for an exact title.
      guard full, complete, difference <= min(6_000_000, song.duration / 100 * 3) else {
        return nil
      }
    }
    return Rank(
      release: release, exactAlbum: release && Self.key(song.album) == Self.key(candidate.album),
      credit: full, guest: complete,
      soundtrack: title.soundtrack == otherTitle.soundtrack, distance: difference)
  }
}
