import AksaraKit
import Foundation

/// Search can return multiple editions. Only adopt timing for a matching
/// title, version and artist within the same duration tolerance as /get.
struct LyricMatch {
  struct Query: Equatable {
    let title, artist: String
  }

  struct Rank: Equatable, Comparable {
    let release, credit, title: Bool
    let distance: Micros
    static func < (a: Self, b: Self) -> Bool {
      if a.release != b.release { return !a.release }
      if a.credit != b.credit { return !a.credit }
      if a.title != b.title { return !a.title }
      return a.distance > b.distance
    }
  }

  private let song: Recording
  private let credits: [String]
  private let title: Title
  private let artist: String
  let queries: [Query]

  init(_ song: Recording, credits: String?) {
    self.song = song
    self.credits = Self.lineup(credits ?? song.artist)
    let original = Query(title: song.title, artist: song.artist)
    title = Title(song.title)
    let shorter = Query(title: title.base, artist: Self.lead(song.artist))
    artist = Self.key(shorter.artist)
    queries =
      original == shorter || title.base.isEmpty || artist.isEmpty
      ? [original] : [original, shorter]
  }

  private static func key(_ value: String) -> String {
    Recording.key(value)
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "–", with: "-")
      .replacingOccurrences(of: "—", with: "-")
  }

  // Strip only a trailing guest credit, never general parentheses, mix names
  // or the part after a hyphen. "Live" and "Acoustic" are different clocks.
  private struct Title {
    let base: String
    let guest: String?
    init(_ raw: String) {
      let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      let pattern = #"(?i)\s+[\(\[]?(?:feat\.?|ft\.?|featuring)\s+[^\(\)\[\]]+[\)\]]?$"#
      guard let range = value.range(of: pattern, options: .regularExpression),
        !LyricMatch.versioned(LyricMatch.key(String(value[range])))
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
    let artist = Title(value).base
    guard let separator = artist.firstIndex(where: { ",;\u{0}".contains($0) }) else {
      return artist
    }
    return artist[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // Accept different separators only when the complete, ordered lineup
  // matches. A band name containing an ampersand must retain both halves.
  private static func lineup(_ value: String) -> [String] {
    let name = Title(key(value))
    let main = name.base.replacingOccurrences(of: " & ", with: ",")
    return main.split { ",;\u{0}".contains($0) }.map { key(String($0)) }
      + (name.guest.map { [$0] } ?? [])
  }

  private static func versioned(_ value: String) -> Bool {
    let terms: Set<Substring> = [
      "live", "acoustic", "remix", "remixes", "mix", "edit", "instrumental", "unplugged",
      "karaoke", "cover", "demo", "session", "sessions", "alternate", "slowed", "sped",
      "nightcore", "rehearsal", "reprise", "concert", "现场", "現場",
    ]
    return value.split(whereSeparator: { !$0.isLetter }).contains { terms.contains($0) }
  }

  func rank(_ candidate: Recording) -> Rank? {
    let otherTitle = Title(candidate.title)
    guard !title.base.isEmpty, !artist.isEmpty, Self.key(title.base) == Self.key(otherTitle.base)
    else { return nil }
    let complete = title.guest == otherTitle.guest
    // A missing guest tag is common. A conflicting guest is a different version.
    if !complete, let guest = otherTitle.guest {
      guard title.guest == nil, credits.dropFirst().contains(guest) else { return nil }
    }
    let album = Self.key(song.album)
    let other = Self.key(candidate.album)
    let release = !album.isEmpty && album == other
    guard album == other || (!Self.versioned(album) && !Self.versioned(other)) else { return nil }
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
    guard difference <= Recording.durationTolerance else { return nil }
    return Rank(release: release, credit: full, title: complete, distance: difference)
  }
}
