import SwiftUI
import WidgetKit

struct DriveEntry: TimelineEntry {
  let date: Date
  let face: DriveFace
}
struct DriveProvider: TimelineProvider {
  func placeholder(in context: Context) -> DriveEntry { DriveEntry(date: .now, face: .init()) }
  func getSnapshot(in context: Context, completion: @escaping (DriveEntry) -> Void) {
    let now = Date()
    // The system may request gallery snapshots for every installed widget.
    // Always provide a fast, anonymous preview, even before first unlock.
    let face = context.isPreview ? DriveFace() : DriveFace.read().current(at: now)
    completion(DriveEntry(date: now, face: face))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<DriveEntry>) -> Void) {
    let now = Date()
    let face = DriveFace.read().current(at: now)
    var entries = [DriveEntry(date: now, face: face)]
    if let deadline = face.until {
      entries.append(DriveEntry(date: deadline, face: face.current(at: deadline)))
    }
    completion(Timeline(entries: entries, policy: .never))
  }
}

@main struct AksaraDriveWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: DriveFace.kind, provider: DriveProvider()) { entry in
      DrivePad(face: entry.face)
        .containerBackground(for: .widget) { DriveBackdrop() }
    }
    .configurationDisplayName("Drive")
    .description("Play your favorite record or control Spotify in CarPlay.")
    .supportedFamilies([.systemSmall])
  }
}
