import AksaraKit
import AksaraServices
import Foundation

// Opt-in live smoke test. Use the fixed simulator fixture, never the user's history.
// Print only counts, avoiding lyrics, artwork and any account data.
@main struct LibraryProof {
  static func main() async {
    guard let appID = ProcessInfo.processInfo.environment["AKSARA_LRCLIB_APP_ID"] else {
      print("Set AKSARA_LRCLIB_APP_ID for this live check.")
      exit(2)
    }
    let song = Recording(title: "Yellow", artist: "Coldplay", album: "Parachutes", duration: 266_773_000)
    do {
      let automatic = try await LyricsLibrary.shared.lookup(song, appID: appID)
      print("Timed cues in automatic match", automatic.score?.cues.count ?? 0)
      let matches = try await LyricsLibrary.shared.alternatives(song, appID: appID)
      print("Timed search results", matches.count)
      guard let score = automatic.score, !score.cues.isEmpty,
        score.journey.lines.count == score.cues.count, !matches.isEmpty
      else {exit(1)}
    } catch {
      print("Live lookup failed.",error.localizedDescription)
      exit(1)
    }
  }
}
