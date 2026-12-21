import Foundation

final class TimedXML: NSObject, XMLParserDelegate {
  var rows = [Row]()
  var row: Row?
  var word: Row.Word?
  var languages = [""]
  var failed = false
  var invalidWord = false

  func read(_ source: String) throws -> [Row] {
    guard !source.contains("<!"), !source.contains("\0") else { throw FormatError.invalid }
    let parser = XMLParser(data: Data(source.utf8))
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    parser.delegate = self
    guard parser.parse(), !failed, languages.count == 1 else { throw FormatError.invalid }
    return rows
  }
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI uri: String?,
    qualifiedName: String?, attributes a: [String: String]
  ) {
    do {
      guard languages.count < 32, languages.count != 1 || name == "tt",
        a["timeContainer"] == nil, a["dur"] == nil,
        ["", "http://www.w3.org/ns/ttml", "http://www.w3.org/2006/10/ttaf1"].contains(uri ?? "")
      else { throw FormatError.unsupported }
      languages.append(a["xml:lang"] ?? a["lang"] ?? languages.last ?? "")
      switch name {
      case "p":
        guard row == nil, let b = a["begin"], let e = a["end"], rows.count < 5000 else {
          throw FormatError.invalid
        }
        row = try Row(
          start: Time.parse(b), end: Time.parse(e), text: "",
          lane: a["ttm:agent"] ?? a["agent"] ?? "", language: languages.last ?? "")
        invalidWord = false
      case "span":
        guard row != nil, word == nil else { throw FormatError.invalid }
        do {
          word = try .init(
            start: Time.parse(a["begin"] ?? ""), end: a["end"].map(Time.parse), text: "")
        } catch { invalidWord = true }
      case "br": self.parser(parser, foundCharacters: "\n")
      case "tt", "body", "div", "head", "metadata", "styling", "style", "layout", "region":
        guard a["begin"] == nil, a["end"] == nil, row == nil else { throw FormatError.unsupported }
      default: throw FormatError.unsupported
      }
    } catch {
      failed = true
      parser.abortParsing()
    }
  }
  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard row != nil else { return }
    row?.text += string
    word?.text += string
    if (row?.text.utf8.count ?? 0) > 4096 {
      failed = true
      parser.abortParsing()
    }
  }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if name == "span", let word {
      row?.words.append(word)
      self.word = nil
    }
    if name == "p", var row {
      if invalidWord { row.words = [] }
      rows.append(row)
      self.row = nil
    }
    if languages.count > 1 { languages.removeLast() }
  }
}

// Bounded, flat block-style Lyricsfile subset. No general YAML evaluation.
enum WordsFile {
  static func read(_ raw: String) throws -> [Row] {
    var version = false
    var lines = false
    var inWords = false
    var rows = [Row]()
    var item = [String: String]()
    var unit = [String: String]()
    var words = [Row.Word]()
    func time(_ s: String) throws -> Micros {
      guard let ms = Micros(s), (0...86_400_000).contains(ms) else { throw FormatError.invalid }
      return ms * 1000
    }
    func finishWord() throws {
      if unit.isEmpty { return }
      guard let text = unit["text"], let start = unit["start_ms"], words.count < 512 else {
        throw FormatError.invalid
      }
      words.append(try .init(start: time(start), end: unit["end_ms"].map(time), text: text))
      unit = [:]
    }
    func finishLine() throws {
      try finishWord()
      if item.isEmpty { return }
      guard let text = item["text"], let start = item["start_ms"], rows.count < 5000 else {
        throw FormatError.invalid
      }
      rows.append(
        try Row(start: time(start), end: item["end_ms"].map(time), text: text, words: words))
      item = [:]
      words = []
      inWords = false
    }
    for line in raw.split(whereSeparator: \.isNewline) {
      let depth = line.prefix { $0 == " " }.count
      var field = String(line.dropFirst(depth))
      if field.isEmpty || field.hasPrefix("#") { continue }
      guard field.utf8.count <= 8192, !field.contains("\t") else { throw FormatError.limit }
      let list = field.hasPrefix("- ")
      if list { field.removeFirst(2) }
      let parts = field.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2 else { throw FormatError.invalid }
      let key = String(parts[0])
      var value = parts[1].trimmingCharacters(in: .whitespaces)
      if value.hasPrefix("\"") {
        value = try JSONDecoder().decode(String.self, from: Data(value.utf8))
      } else if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
        value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
      } else if let c = value.first, "!&*{|[>".contains(c) {
        throw FormatError.unsupported
      }
      if depth == 0 && key == "version" && !version && value == "1.0" {
        version = true
        continue
      }
      if depth == 0 && key == "lines" && version && !lines && value.isEmpty {
        lines = true
        continue
      }
      guard lines else { throw FormatError.unsupported }
      if list && depth == 2 {
        try finishLine()
      } else if list && depth == 6 && inWords {
        try finishWord()
      } else if list || depth != (inWords ? 8 : 4) {
        throw FormatError.invalid
      }
      if key == "words" && depth == 4 && value.isEmpty {
        inWords = true
        continue
      }
      guard ["text", "start_ms", "end_ms"].contains(key) else { throw FormatError.unsupported }
      if inWords {
        guard unit.updateValue(value, forKey: key) == nil else { throw FormatError.invalid }
      } else {
        guard item.updateValue(value, forKey: key) == nil else { throw FormatError.invalid }
      }
    }
    try finishLine()
    guard version && lines else { throw FormatError.unsupported }
    return rows
  }
}
