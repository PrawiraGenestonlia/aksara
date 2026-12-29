import AksaraKit
import AksaraServices
import SwiftUI

enum SpeakerName {
  #if os(macOS)
    private static let local = Host.current().localizedName
  #endif
  static func display(_ name: String, type: String) -> String {
    #if os(macOS)
      if type.localizedCaseInsensitiveCompare("computer") == .orderedSame, let local,
        name.compare(local, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
      {
        return "This Mac"
      }
      if let model = name.range(of: "MacBook", options: .caseInsensitive),
        name.count > 29
      {
        return String(name[model.lowerBound...].prefix(while: { $0 != "(" })).trimmingCharacters(
          in: .whitespaces)
      }
    #endif
    return name.count > 32 ? String(name.prefix(30)) + "…" : name
  }
}

extension PlayingTrack {
  var compactOutput: String {
    if source == .appleMusic { return "Apple Music" }
    let short = SpeakerName.display(device, type: deviceType)
    let label = short == "This Mac" ? "this Mac" : short
    return (playing ? "Playing on " : "Paused on ") + label
  }
}

extension Endpoint {
  var shortName: String { SpeakerName.display(name, type: type) }
}

/// A selection stays on the shelf until an available player accepts it.
struct OutputPicker: View {
  let spotify: SpotifySession
  let play: (Release, Release?, String) -> Void
  @State private var revision = 0
  @State private var searching = true
  @State private var failure: String?
  @Environment(\.scenePhase) private var phase

  private func select(_ device: Endpoint) {
    guard let id = device.id, device.controllable else { return }
    let pick = spotify.pendingPick
    spotify.choose(id)
    spotify.closeOutputs()
    if let pick { play(pick.entry, pick.parent, id) }
  }
  private func symbol(_ device: Endpoint) -> String {
    switch device.type.lowercased() {
    case "computer": "desktopcomputer"
    case "smartphone": "iphone"
    case "tv", "stb": "tv"
    case "tablet": "ipad"
    default: "hifispeaker"
    }
  }
  @ViewBuilder private var empty: some View {
    VStack(spacing: television ? 26 : 12) {
      Image(systemName: "hifispeaker.2").font(.largeTitle).foregroundStyle(brass)
      Text(failure ?? "No speakers available").font(.headline)
      Text("Open Spotify on the device you want to hear, then refresh this list.").opacity(0.78)
      #if os(macOS)
        if let url = NSWorkspace.shared.urlForApplication(
          withBundleIdentifier: "com.spotify.client")
        {
          Button("Open Spotify") { NSWorkspace.shared.open(url) }.tabStyle().frame(minHeight: 44)
        }
      #elseif os(iOS)
        Button("Open Spotify") {
          UIApplication.shared.open(URL(string: "spotify:")!) { opened in
            if !opened { failure = "Open Spotify on another device" }
          }
        }.tabStyle().frame(minHeight: 44)
      #endif
    }.multilineTextAlignment(.center).padding(.vertical, 14)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: television ? 32 : 16) {
      if let pick = spotify.pendingPick {
        HStack(spacing: television ? 36 : 16) {
          Jacket(url: pick.entry.cover, title: pick.entry.name, side: television ? 115 : 64)
          VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: pick.entry.name).font(.title2.bold()).lineLimit(2)
            Text("Choose where to play").foregroundStyle(brass)
          }
        }
      } else {
        Text("Choose speaker").font(.title2.bold())
        Text("Choose a default for new records. This won’t start playback.").foregroundStyle(
          ivory.opacity(0.76))
      }
      Divider()
      ScrollView {
        VStack(spacing: television ? 20 : 6) {
          if searching {
            ProgressView().padding(26)
          } else if spotify.devices.isEmpty || failure != nil {
            empty
          } else {
            ForEach(spotify.devices) { device in
              Button {
                select(device)
              } label: {
                HStack(spacing: television ? 26 : 14) {
                  Image(systemName: symbol(device)).frame(width: television ? 64 : 24)
                  Text(verbatim: device.name).font(.headline).lineLimit(2)
                  Spacer()
                  if spotify.pendingPick != nil {
                    Label("Play here", systemImage: "play.fill").foregroundStyle(brass).fixedSize()
                      .font(
                        television
                          ? .system(size: 26, weight: .semibold) : .subheadline.weight(.semibold))
                  } else if device.id == spotify.pinned {
                    Image(systemName: "checkmark")
                  }
                }.padding(.horizontal, television ? 30 : 14).frame(minHeight: television ? 96 : 56)
                  #if !os(macOS)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                  #endif
                  .contentShape(Rectangle())
              }.outlineStyle().accessibilityLabel(device.name)
                .accessibilityHint(
                  spotify.pendingPick == nil ? "Save as default speaker" : "Play here")
            }
          }
        }.frame(maxWidth: .infinity).padding(television ? 16 : 4)
      }
      HStack {
        Button {
          revision += 1
        } label: {
          Label("Refresh", systemImage: "arrow.clockwise").frame(minHeight: 44)
        }
        .tabStyle().disabled(searching)
        Spacer()
        Button("Cancel") { spotify.closeOutputs() }.tabStyle().frame(minHeight: 44)
      }
    }
    .padding(television ? 70 : 24)
    #if os(macOS)
      .frame(width: 462, height: 430)
    #elseif os(iOS)
      .presentationDetents([.fraction(0.66), .large])
    #else
      .frame(maxWidth: 1030, maxHeight: 900)
      .onExitCommand { spotify.closeOutputs() }
    #endif
    .foregroundStyle(ivory).background(RecordWall()).preferredColorScheme(.dark)
    .onChange(of: phase) { if phase == .active { revision += 1 } }
    .task(id: revision) {
      searching = true
      failure = nil
      do { try await spotify.discover() } catch {
        if Task.isCancelled { return }
        failure =
          (error as? SpotifySession.Problem)?.localizedDescription ?? "Couldn’t refresh speakers"
      }
      if !Task.isCancelled { searching = false }
    }
  }
}
