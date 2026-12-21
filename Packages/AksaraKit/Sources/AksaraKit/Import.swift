import Foundation

enum Time {
  // Restrict each field before arithmetic, and parse fractions without binary rounding.
  static func parse(_ input: String) throws -> Micros {
    let raw = input.hasSuffix("s") ? String(input.dropLast()) : input
    let p = raw.split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(p.count), raw.utf8.count < 32 else { throw FormatError.invalid }
    var seconds: Micros = 0
    for (i, part) in p.enumerated() {
      let fields = part.split(separator: ".", omittingEmptySubsequences: false)
      guard fields.count == 1 || (fields.count == 2 && i == p.count - 1),
        let n = Micros(fields[0]), (0...86400).contains(n), i == 0 || n < 60
      else { throw FormatError.invalid }
      seconds = seconds * 60 + n
      guard seconds <= 86400 else { throw FormatError.invalid }
      if fields.count == 2 {
        guard (1...6).contains(fields[1].count), fields[1].allSatisfy(\.isNumber),
          let us = Micros((fields[1] + "000000").prefix(6))
        else { throw FormatError.invalid }
        return seconds * 1_000_000 + us
      }
    }
    return seconds * 1_000_000
  }
}

public enum Importer {
  public static func read(
    _ source: String, format: String = "lrc", duration: Micros, identity: String = ""
  ) throws -> Score {
    guard source.utf8.count <= 1_048_576 else { throw FormatError.limit }
    let raw = source.hasPrefix("\u{feff}") ? String(source.dropFirst()) : source
    let rows: [Row]
    switch format.lowercased() {
    case "lrc": rows = try lrc(raw)
    case "ttml", "xml": rows = try TimedXML().read(raw)
    case "yaml", "yml": rows = try WordsFile.read(raw)
    default: throw FormatError.unsupported
    }
    return try Score(rows: rows, duration: duration, identity: identity)
  }

  static func lrc(_ raw: String) throws -> [Row] {
    var offset: Micros = 0
    var rows = [Row]()
    var work = 0
    for line in raw.split(whereSeparator: \.isNewline) {
      var tail = line[...]
      var stamps = [Micros]()
      while tail.first == "[", let close = tail.firstIndex(of: "]") {
        let token = String(tail[tail.index(after: tail.startIndex)..<close])
        if token.lowercased().hasPrefix("offset:") {
          guard let ms = Micros(token.dropFirst(7).trimmingCharacters(in: .whitespaces)),
            (-86_400_000...86_400_000).contains(ms)
          else { throw FormatError.invalid }
          offset = ms * 1000
        } else if token.first?.isNumber == true, token.contains(":") {
          stamps.append(try Time.parse(token))
        } else if !stamps.isEmpty {
          break
        }
        tail = tail[tail.index(after: close)...]
      }
      guard let base = stamps.first else { continue }
      work += stamps.count * tail.utf8.count
      guard rows.count + stamps.count <= 5000, work <= 1_048_576, tail.utf8.count <= 16384 else {
        throw FormatError.limit
      }
      var text = ""
      var words = [Row.Word]()
      var terminal: Micros?
      while !tail.isEmpty {
        if tail.first == "<", let close = tail.prefix(32).firstIndex(of: ">"),
          let time = try? Time.parse(String(tail[tail.index(after: tail.startIndex)..<close]))
        {
          if !words.isEmpty { words[words.count - 1].end = time }
          tail = tail[tail.index(after: close)...]
          if tail.isEmpty { terminal = time } else { words.append(.init(start: time, text: "")) }
        } else {
          let c = tail.removeFirst()
          text.append(c)
          if !words.isEmpty { words[words.count - 1].text.append(c) }
        }
      }
      for stamp in stamps {
        let delta = stamp - base
        let spans = words.map {
          Row.Word(start: $0.start + delta, end: $0.end.map { $0 + delta }, text: $0.text)
        }
        let close = terminal.flatMap {
          $0 > base && $0 > (words.last?.start ?? base) ? $0 + delta : nil
        }
        rows.append(Row(start: stamp, end: close, text: text, words: spans))
      }
    }
    for i in rows.indices {
      rows[i].start -= offset
      rows[i].end = rows[i].end.map { $0 - offset }
      rows[i].words = rows[i].words.map {
        .init(start: $0.start - offset, end: $0.end.map { $0 - offset }, text: $0.text)
      }
    }
    return rows
  }
}
