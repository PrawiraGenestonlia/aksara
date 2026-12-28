import AksaraKit
import AksaraServices
import SwiftUI

/// This profile stays inside the phone app. The widget gets a short title,
/// an opaque revision, and short-lived action feedback.
struct CarProfile: Codable, Equatable {
  private static let key = "car-profile"
  var record: Release?
  var revision = ""
  var device = ""
  var name: String?

  static func load() -> Self {
    guard let bytes = UserDefaults.standard.data(forKey: key),
      let value = try? JSONDecoder().decode(Self.self, from: bytes)
    else { return Self() }
    return value
  }
  func save() {
    UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
  }
  func clear() {
    UserDefaults.standard.removeObject(forKey: Self.key)
    DriveFace().publish()
  }
  var face: DriveFace {
    DriveFace(preset: record.map { String($0.name.prefix(60)) }, revision: revision)
  }
  func report(_ outcome: DriveReply) -> DriveReply {
    var card = face
    card.note = outcome.rawValue
    card.until = Date().addingTimeInterval(10)
    card.publish()
    return outcome
  }
}

struct CarPreferences: View {
  let spotify: SpotifySession
  @State private var issue: String?
  @State private var reading = false
  @State private var deviceIssue = false
  @State private var revision = 0
  private var preview: some View {
    DrivePad(face: spotify.car.face)
      .padding(15).frame(width: 166, height: 166)
      .background(DriveBackdrop())
      .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
      .shadow(color: .black.opacity(0.38), radius: 10, y: 6)
      .allowsHitTesting(false).accessibilityElement(children: .ignore)
      .accessibilityLabel("CarPlay widget preview")
  }
  var body: some View {
    Form {
      Section {
        VStack(spacing: 18) {
          preview
          Text(
            "While parked, go to iPhone Settings → General → CarPlay → your car → Widgets → Add Widgets → Aksara → Drive."
          )
          .multilineTextAlignment(.center).font(.callout).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 6)
      }.listRowBackground(Color.clear)
      Section {
        VStack(alignment: .leading, spacing: 5) {
          Label("“Siri, drive with Aksara”", systemImage: "waveform")
            .font(.headline)
          Text(
            spotify.car.record == nil
              ? "Resume Spotify hands-free, even without the widget."
              : "Start your favorite hands-free, even without the widget."
          )
          .font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
        Toggle(
          "Allow while locked",
          isOn: Binding(
            get: { spotify.driveWhileLocked },
            set: { on in
              do { try spotify.setDriveWhileLocked(on) } catch {
                issue = "Couldn’t update Spotify access. Unlock this iPhone and try again."
              }
            })
        ).disabled(!spotify.canControl || spotify.busy || spotify.sending)
        NavigationLink {
          DriveRecords(spotify: spotify)
        } label: {
          LabeledContent("Favorite", value: spotify.car.record?.name ?? "Choose music").lineLimit(1)
        }.disabled(!spotify.hasLibrary)
      } footer: {
        Text(
          "Allow Aksara to use your Spotify sign-in after this iPhone’s first unlock. iOS may still require authentication."
        )
      }
      Section {
        NavigationLink {
          List {
            Button {
              spotify.setCarDevice(nil)
            } label: {
              Label(
                "Automatic",
                systemImage: spotify.car.device.isEmpty ? "checkmark.circle.fill" : "circle")
            }
            ForEach(spotify.devices) { device in
              Button {
                spotify.setCarDevice(device)
              } label: {
                Label(
                  device.name,
                  systemImage: device.id == spotify.car.device ? "checkmark.circle.fill" : "circle")
              }
            }
            if reading { ProgressView() }
            if deviceIssue {
              Text("No players found. Check Spotify and try again.").foregroundStyle(.secondary)
            }
            Button("Refresh") { revision += 1 }.disabled(reading)
          }
          .navigationTitle("Car player")
          .task(id: revision) {
            deviceIssue = false
            reading = true
            defer { reading = false }
            do {
              try await spotify.discover()
              deviceIssue = spotify.devices.isEmpty
            } catch { if !Task.isCancelled { deviceIssue = true } }
          }
        } label: {
          LabeledContent("Car player", value: spotify.car.name ?? "Automatic").lineLimit(1)
        }
      } footer: {
        Text(
          "Automatic follows a phone on Spotify. Choose a specific player if you have several phones or use Spotify in the car. Controls leave other speakers alone."
        )
      }
      Section {
        Text(
          "CarPlay widgets require iOS 26 or later. Buttons work on supported touchscreens. Lyrics stay off the car display."
        ).font(.footnote).foregroundStyle(.secondary)
      }.listRowBackground(Color.clear)
    }.navigationTitle("CarPlay").navigationBarTitleDisplayMode(.inline)
      .alert(
        "CarPlay", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })
      ) {
        Button("OK") { issue = nil }
      } message: {
        Text(issue ?? "")
      }
  }
}

private struct DriveRecords: View {
  let spotify: SpotifySession
  @Environment(\.dismiss) private var dismiss
  @State private var category: Shelf = .playlists
  @State private var offset = 0
  @State private var next: Int?
  @State private var items: [Release] = []
  @State private var loading = true
  @State private var problem = false
  @State private var savedError = false
  @State private var revision = 0

  private func select(_ item: Release?) {
    do {
      try spotify.setCarRecord(item)
      dismiss()
    } catch { savedError = true }
  }
  var body: some View {
    List {
      Picker("Library", selection: $category) {
        ForEach(Shelf.allCases, id: \.self) { shelf in Text(shelf.rawValue).tag(shelf) }
      }.pickerStyle(.segmented)
      Button("Controls only") { select(nil) }
      ForEach(items, id: \.uri) { item in
        Button {
          select(item)
        } label: {
          HStack(spacing: 12) {
            Jacket(url: item.cover, title: item.name, side: 46)
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: item.name).font(.headline).lineLimit(1)
              Text(verbatim: item.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(
                1)
            }
            Spacer()
            if spotify.car.record?.uri == item.uri { Image(systemName: "checkmark") }
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if loading {
        ProgressView()
      } else if problem {
        Button("Try again") { revision += 1 }
      } else if let next {
        ProgressView().accessibilityLabel("Loading music").id(next)
          .onScrollVisibilityChange(threshold: 0.01) { visible in
            if visible && next > offset && !loading { offset = next }
          }
      } else if items.isEmpty {
        Text("Nothing saved here yet.")
      }
    }.navigationTitle("CarPlay favorite")
      .onChange(of: category) {
        items = []
        next = nil
        offset = 0
      }
      .task(id: "\(category.rawValue)-\(offset)-\(revision)") {
        loading = true
        problem = false
        do {
          let result = try await spotify.library(category, parent: nil, offset: offset)
          try Task.checkCancellation()
          if let cursor = result.next, cursor <= offset { throw FormatError.invalid }
          if offset == 0 { items = [] }
          var seen = Set(items.map(\.uri))
          items += result.entries.filter { seen.insert($0.uri).inserted }
          next = result.next
        } catch { if !Task.isCancelled { problem = true } }
        if !Task.isCancelled { loading = false }
      }.alert("Couldn’t update the widget", isPresented: $savedError) { Button("OK") {} }
  }
}
