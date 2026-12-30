import AksaraKit
import Foundation

/// Rank plausible releases. Always prefer the player's duration window.
struct LyricMatch {
  struct Query: Equatable {
    let title, artist: String
  }

  struct Rank: Equatable, Comparable {
    let release, exactAlbum, credit, guest, soundtrack: Bool
    let distance: Micros
    var outsideTolerance: Bool { distance > Recording.durationTolerance }

    // A catalog can include a few extra seconds of silence. Only take this
    // path after checking every plausible result for competing timelines.
    func acceptsAlone(for duration: Micros, cues: [Cue]) -> Bool {
      guard outsideTolerance else { return true }
      guard exactAlbum, credit, guest, soundtrack,
        distance <= min(3_500_000, duration * 15 / 1000),
        let first = cues.first(where: { !$0.motif.isEmpty })
      else { return false }
      return cues.contains { $0.start > first.start && !$0.motif.isEmpty }
    }

    static func < (a: Self, b: Self) -> Bool {
      if a.outsideTolerance != b.outsideTolerance { return a.outsideTolerance }
      if a.outsideTolerance && a.distance != b.distance { return a.distance > b.distance }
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
    let original = Query(title: song.title, artist: song.artist)
    title = Title(song.title)
    self.credits = Self.lineup(credits ?? song.artist)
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
      guard let tag = value.firstMatch(
        of: #/(?i)\s+(?:[-–—]\s+)?[(\[]?(?:feat\.?|ft\.?|featuring)\s+([^()\[\]]+)[)\]]?$/#
      ), tag.1.firstMatch(of: #/\s+[-–—]\s+/#) == nil,
        LyricMatch.editions(LyricMatch.key(String(tag.1))).isEmpty
      else {
        base = value
        guest = nil
        return
      }
      base = String(value[..<tag.range.lowerBound])
      guest = LyricMatch.key(String(tag.1))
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
    let artists = main.split { ",;\u{0}".contains($0) }.map { key(String($0)) }
    return including(name.guest, in: artists)
  }

  // Mac can put the guest only in the title. Connect can repeat the same
  // guest in its artist list. Keep the original list for lead-only checks.
  private static func including(_ guest: String?, in artists: [String]) -> [String] {
    guard let guest, !artists.contains(guest) else { return artists }
    return artists + [guest]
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
    // A missing guest tag is common. A conflicting guest is a different version.
    if let guest = otherTitle.guest, title.guest != guest {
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
    let lineup = Self.including(otherTitle.guest, in: Self.lineup(credited))
    let full = !credits.isEmpty && lineup == Self.including(title.guest, in: credits)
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
      // Larger differences still require agreement between releases.
      guard full, difference <= min(6_000_000, song.duration / 100 * 3) else {
        return nil
      }
    }
    return Rank(
      release: release, exactAlbum: release && Self.key(song.album) == Self.key(candidate.album),
      credit: full, guest: title.guest == otherTitle.guest || full,
      soundtrack: title.soundtrack == otherTitle.soundtrack, distance: difference)
  }
}
