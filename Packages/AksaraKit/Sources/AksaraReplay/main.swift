import AksaraKit
import Foundation

// Standalone brief dialect. The original kit's JSON schema was not included.
struct Case: Decodable {
  let id, group: String
  let file: String?
  let duration, at, residual, advance, error: Micros?
  let anchors: [Anchor]?
  let readings: [[Micros]]?
  let trusted, validated: Bool?
  let density: Double?
  let recording: Recording?
  let candidates: [Recording]?
  func run(root: URL) throws -> Any {
    switch group {
    case "clock":
      var timeline = Timeline()
      for a in anchors ?? [] { timeline.push(a) }
      return timeline.sample(host: at ?? 0, residual: residual ?? 0, advance: advance ?? 0) as Any?
        ?? NSNull()
    case "sync":
      let xs = (readings ?? []).compactMap {
        $0.count == 4 ? Exchange($0[0], $0[1], $0[2], $0[3]) : nil
      }
      return Exchange.estimate(xs)?.offset as Any? ?? NSNull()
    case "precision":
      return Tier.select(
        trusted: trusted == true, age: at ?? 0, error: error ?? -1, validated: validated == true,
        density: density ?? 0
      ).rawValue
    case "identity":
      return recording?.resolve(candidates ?? [], consent: trusted == true) as Any? ?? NSNull()
    case "policy":
      return Permission.display.allowed(
        lyrics: .display, consent: trusted == true ? .display : [], fresh: true, trusted: false
      ).rawValue
    default:
      guard let file else { throw FormatError.invalid }
      let path = root.appendingPathComponent(file).standardizedFileURL.resolvingSymlinksInPath()
      guard path.path.hasPrefix(root.path + "/"),
        try path.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
      else { throw FormatError.invalid }
      let handle = try FileHandle(forReadingFrom: path)
      defer { try? handle.close() }
      guard let data = try handle.read(upToCount: 1_048_577),
        let raw = String(data: data, encoding: .utf8)
      else { throw FormatError.invalid }
      if group == "blue" {
        return try BlueStatus.parse(raw).transport(approved: ["LocalMusic"], hasScore: true)
      }
      let score = try Importer.read(raw, format: path.pathExtension, duration: duration ?? 0)
      if group == "motion" { return score.family.rawValue }
      return score.indices(at: at ?? 0).first as Any? ?? NSNull()
    }
  }
}
let args = CommandLine.arguments
do {
  guard args.count >= 3 else { throw FormatError.invalid }
  let cases = try JSONDecoder().decode(
    [Case].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
  let root = URL(fileURLWithPath: args[2], isDirectory: true).standardizedFileURL
    .resolvingSymlinksInPath()
  var out = [String: Any]()
  for c in cases where args.count == 3 || args.dropFirst(4).contains(c.group) {
    out[c.id] = try c.run(root: root)
  }
  FileHandle.standardOutput.write(
    try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]))
} catch {
  FileHandle.standardError.write(Data("Invalid AksaraReplay input or fixture.\n".utf8))
  exit(1)
}
