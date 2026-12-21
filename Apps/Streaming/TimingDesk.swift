import AksaraKit
import SwiftUI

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
            Button("Done") { dismiss() }.tabStyle().frame(minHeight: 44)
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
            let id = Bundle.main.object(forInfoDictionaryKey: "AksaraLyricsAppID") as? String ?? ""
            rows = try await LyricsLibrary.shared.alternatives(track.song, appID: id)
            if rows.isEmpty { report = "No other timed versions found." }
          } catch {
            if !Task.isCancelled { report = "Couldn’t load versions from LRCLIB. Try again later." }
          }
        }
    }.background(paper.ignoresSafeArea()).preferredColorScheme(.dark)
      #if os(macOS)
        .frame(width: 550, height: 560)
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
