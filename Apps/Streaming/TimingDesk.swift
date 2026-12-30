import AksaraKit
import AksaraServices
import SwiftUI

/// Automatic matches and manual corrections must use the same transport.
@MainActor enum LyricSource {
  #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
    private static var silent: Bool {
      previewArguments.contains("--proof") || previewArguments.contains("--apple-proof")
    }
    private static let fixture = LyricsLibrary.simulated(
      delay: previewArguments.contains("--search-proof") ? .milliseconds(2200) : .milliseconds(120)
    ) { request in
      guard let url = request.url,
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
      else { throw LyricsLibrary.Failure.invalid }
      let fields = Dictionary(
        uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
      let title = fields["track_name"] ?? ""
      let opening =
        title == "Quiet Crossing" ? "The ferry turns to silver" : "A ripple on the water"
      let search = previewArguments.contains("--search-proof")
      let delayed = search && title == "After Rain"
      let featured = search && title == "Quiet Crossing"
      if search && parts.path == "/api/get" { throw LyricsLibrary.Failure.missing }
      // The paused second track can only match after dropping the guest
      // suffix from the query and checking the credits on a 244 s release.
      if search && !delayed && !featured { return Data("[]".utf8) }
      let row: [String: Any] = [
        "id": 7, "trackName": title,
        "artistName": featured ? "Still Water, Bay" : fields["artist_name"] ?? "",
        "albumName": fields["album_name"] ?? (delayed ? "Cover Collaborations" : "Harbour"),
        "instrumental": false,
        "duration": Double(fields["duration"] ?? "") ?? (delayed ? 120 : featured ? 244 : 186),
        "syncedLyrics":
          "[00:00.00]\(opening)\n[00:06.00]Fold the moon into the tide\n[00:12.00]The last boat slips away\n[00:20.00]Lanterns drift across the bay\n[00:32.00]Carry the light\n[00:46.00]Follow the current",
      ]
      if parts.path == "/api/search" {
        // A delayed automatic match must resolve the same conflicting
        // release data as the manual picker, without needing a selection.
        if delayed {
          var duplicate = row
          duplicate["id"] = 8
          duplicate["albumName"] = "Cover Collaborations - EP"
          duplicate["syncedLyrics"] = (row["syncedLyrics"] as? String)?.replacingOccurrences(
            of: "[00:20.00]", with: "[00:20.10]")
          var outlier = row
          outlier["id"] = 9
          outlier["syncedLyrics"] = "[00:05.00]Other timing"
          return try JSONSerialization.data(withJSONObject: [outlier, row, duplicate])
        }
        return try JSONSerialization.data(withJSONObject: [row])
      }
      return try JSONSerialization.data(withJSONObject: row)
    }
  #endif

  static var library: LyricsLibrary {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if silent { return fixture }
    #endif
    return .shared
  }
  static var appID: String {
    #if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
      if silent { return "silent-preview" }
    #endif
    return Bundle.main.object(forInfoDictionaryKey: "AksaraLyricsAppID") as? String ?? ""
  }
}

struct RecordingPicker: View {
  let track: PlayingTrack
  let use: (LyricsLibrary.Alternative?) -> Void
  let alternative: String?
  @Environment(\.dismiss) private var dismiss
  @State private var rows = [LyricsLibrary.Alternative]()
  @State private var searching = true
  @State private var report = ""
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: television ? 32 : 18) {
          HStack {
            Text("Other versions").font(.title2.bold())
            Spacer()
            #if !os(tvOS)
              Button("Done") { dismiss() }.tabStyle().frame(minHeight: 44)
            #endif
          }
          Text(verbatim: track.song.title).font(.headline).foregroundStyle(brass)
          if searching { ProgressView() }
          if let alternative {
            Text("Using " + alternative).font(.headline)
            Button("Restore automatic match") {
              use(nil)
              dismiss()
            }.tabStyle()
          }
          if !report.isEmpty { Text(report).font(.subheadline) }
          ForEach(rows) { row in
            Button {
              use(row)
              dismiss()
            } label: {
              VStack(alignment: .leading) {
                Text(
                  verbatim: row.name + " · "
                    + String(format: "%d:%02d", row.seconds / 60, row.seconds % 60)
                ).bold()
                Text(verbatim: row.artist + " · " + row.album).font(.subheadline)
              }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }.outlineStyle()
          }
        }.frame(maxWidth: television ? 1220 : .infinity).padding(television ? 58 : 22)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LibraryBackdrop().ignoresSafeArea())
        .task {
          defer { searching = false }
          report = ""
          do {
            rows = try await LyricSource.library.alternatives(
              track.song, appID: LyricSource.appID, credits: track.artists)
            if rows.isEmpty { report = "No other timed versions found." }
          } catch {
            if !Task.isCancelled { report = "Couldn’t load versions from LRCLIB. Try again later." }
          }
        }
    }.background(paper.ignoresSafeArea()).preferredColorScheme(.dark)
      #if os(macOS)
        .frame(width: 550, height: 560)
      #elseif os(tvOS)
        .onExitCommand { dismiss() }
      #endif
  }
}

extension View {
  @ViewBuilder func theater<Content: View>(
    _ visible: Binding<Bool>, @ViewBuilder content: @escaping () -> Content
  ) -> some View {
    #if os(macOS)
      sheet(isPresented: visible, content: content)
    #else
      fullScreenCover(isPresented: visible, content: content)
    #endif
  }
}
