import AksaraKit
import SwiftUI

@main struct Companion: App {
  @State var receiver = Receiver()
  @Environment(\.scenePhase) var phase
  init() { loadFaces() }
  var body: some Scene {
    WindowGroup {
      #if os(iOS)
        PhoneHome()
      #else
        CompanionView(receiver: receiver)
          .preferredColorScheme(.dark)
          .onChange(of: phase, initial: true) { _, new in
            if new == .active {
              #if DEBUG
                if CommandLine.arguments.contains("--silent-study") {
                  receiver.study()
                  return
                }
              #endif
              if !receiver.connected { receiver.restore() }
            } else if new == .background {
              receiver.disconnect()
            }
          }
      #endif
    }
  }
}

struct CompanionView: View {
  @Bindable var receiver: Receiver
  @State private var options = false
  @AppStorage("larger") private var larger = false
  @AppStorage("still") private var still = false
  @AppStorage("delay") private var delay = 0.0
  @AppStorage("language") private var language = "Original"
  var body: some View {
    ZStack {
      let running = receiver.preview != nil || receiver.timeline.last?.playing == true
      TimelineView(
        .animation(
          minimumInterval: running ? 1 / 60.0 : 0.5,
          paused: receiver.timeline.last == nil && !running)
      ) { _ in
        let now = uptime()
        let time = receiver.instant(now, delay: delay)
        Stage(
          score: time == nil ? nil : receiver.score, time: time ?? 0, still: still, larger: larger
        )
        .opacity((receiver.pausedAt.map { now - $0 > 90_000_000 } ?? false) ? 0.3 : 1)
      }
      #if os(tvOS)
        Button {
          options = true
        } label: {
          if !receiver.connected && receiver.preview == nil {
            VStack(spacing: 20) {
              Text("Aksara").font(.custom("CormorantGaramond-Regular", size: 130))
              Text("Select to connect a Mac").font(.headline)
            }.foregroundStyle(ink)
          } else {
            Color.clear.frame(width: 180, height: 90)
          }
        }.buttonStyle(.plain)
      #else
        VStack {
          HStack {
            Text("Aksara").font(.custom("CormorantGaramond-Regular", size: 36))
            Spacer()
            Button {
              options = true
            } label: {
              Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
            }.accessibilityLabel("Room settings")
          }
          Spacer()
          if receiver.preview == nil && !receiver.connected {
            Button("Connect to Mac") { options = true }.buttonStyle(.borderedProminent).tint(ink)
              .foregroundStyle(paper)
            Button("Preview a silent study") { receiver.study() }.padding(.vertical)
            Spacer()
          }
          Text(receiver.status).font(.subheadline)
          if receiver.timeline.last != nil {
            HStack(spacing: 38) {
              Button {
                receiver.command(.previous)
              } label: {
                Image(systemName: "backward.fill")
              }.accessibilityLabel("Previous on Mac")
              Button {
                receiver.command(.toggle)
              } label: {
                Image(
                  systemName: receiver.timeline.last?.playing == true ? "pause.fill" : "play.fill")
              }.accessibilityLabel("Play or pause Mac")
              Button {
                receiver.command(.next)
              } label: {
                Image(systemName: "forward.fill")
              }.accessibilityLabel("Next on Mac")
            }.font(.title2).padding().disabled(!receiver.controlsAllowed).opacity(
              receiver.controlsAllowed ? 1 : 0.4)
            Text(receiver.controlsAllowed ? "Mac playback" : "Enable controls on the Mac").font(
              .caption)
          }
        }.padding(24).foregroundStyle(ink)
      #endif
    }
    .background(paper.ignoresSafeArea())
    .sheet(isPresented: $options) {
      NavigationStack {
        Form {
          Section("Room") {
            Text(receiver.status)
            if let room = receiver.room { Text(room) }
            if !receiver.connected {
              Text(
                "Connect over your local network. Enter the private key from the Aksara room settings on your Mac."
              )
              SecureField("Pairing key", text: $receiver.key).textInputAutocapitalization(.never)
                .autocorrectionDisabled()
              Button("Connect and trust Mac") { receiver.connect(receiver.key) }
              Button("Reconnect saved Mac") {
                receiver.disconnect()
                receiver.restore()
              }
            }
            Button("Forget Mac") { receiver.forget() }
          }
          Section("Display") {
            Toggle("Larger type", isOn: $larger)
            Toggle("Reduce motion", isOn: $still)
            Picker("Preferred language", selection: $language) {
              ForEach(["Original", "English", "中文", "Bahasa Indonesia"], id: \.self) { Text($0) }
            }
            Text("Local studies use the original language.")
            #if os(tvOS)
              Text("Picture delay  \(Int(delay)) ms")
              Button("Earlier") { delay = max(-1000, delay - 20) }
              Button("Later") { delay = min(4000, delay + 20) }
            #else
              Stepper("Picture delay  \(Int(delay)) ms", value: $delay, in: -1000...4000, step: 20)
            #endif
          }
          Section("Silent previews") {
            ForEach(0..<3) { i in
              Button(["After Rain", "Paper Birds", "Senja"][i]) {
                receiver.study(i)
                options = false
              }
            }
            Button("Stop preview and reconnect") {
              receiver.disconnect()
              receiver.restore()
              options = false
            }
          }
          Button("Done") { options = false }
        }.navigationTitle("Aksara")
          #if os(iOS)
            .toolbar { Button("Done") { options = false } }
          #endif
      }
    }
  }
}
