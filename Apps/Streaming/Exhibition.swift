import AksaraKit
import SwiftUI

/// A silent, unbounded installation. It never reads a player clock or changes a
/// listening session. The currently active piece owns its palette and timing.
struct Exhibition: View {
  let leave: () -> Void
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduce
  @AppStorage("still") private var still = false
  @State private var mode = RoomMode.world
  @State private var index = 0
  @State private var custom: ArtPiece?
  @State private var directed: StageDesign?
  @State private var clock = ExhibitionClock(at: uptime())
  @State private var generation = 0
  @State private var outgoing: Layer?
  @State private var dissolving = false
  @State private var words = true
  @State private var hidden = false
  @State private var writing: Bool
  @State private var draft = ""
  @State private var rendering = false
  @State private var problem = false
  @FocusState private var focus: Target?
  private enum Target { case stage, mode, hide, next, pause, done, write, previous, words }
  private var piece: ArtPiece { custom ?? ArtPiece.collection[index] }
  private var design: StageDesign { directed ?? StageDesign(pair: ScenePair.all[piece.pair ?? 54]) }
  private var quiet: Bool { still || reduce }
  private var suspended: Bool { phase != .active || writing }
  private var running: Bool { !clock.paused && !suspended }
  private var transition: Animation? { quiet ? nil : .easeInOut(duration: 0.55) }

  // Keep the existing Metal surface over its successor while the new one
  // draws. Only the incoming surface continues to request animation frames.
  private struct Layer: Identifiable {
    let id: Int
    let score: Score
    let words: Bool
    let style: StageDesign
    let view: RoomMode
    let repeats: Bool
    var held: Micros?
    func time(_ elapsed: Micros) -> Micros {
      if let held { return held }
      return repeats ? elapsed % score.duration : min(elapsed, score.duration - 1)
    }
  }
  private var current: Layer {
    Layer(
      id: generation, score: piece.score, words: words,
      style: design, view: mode, repeats: custom != nil)
  }
  private func beginChange() {
    var previous = current
    previous.held = previous.time(clock.time(at: uptime()))
    outgoing = quiet ? nil : previous
    dissolving = false
    generation += 1
  }

  init(write: Bool = false, leave: @escaping () -> Void) {
    _writing = State(initialValue: write)
    self.leave = leave
  }

  private func change(_ step: Int) {
    let count = ArtPiece.collection.count
    beginChange()
    if custom == nil {
      index = (index + step + count) % count
    }
    custom = nil
    directed = nil
    clock.restart(at: uptime())
  }

  private func toggle() {
    clock.toggle(at: uptime())
    if clock.paused && hidden { reveal() }
  }
  private func reveal() {
    withAnimation(quiet ? nil : .easeOut(duration: 0.24)) { hidden = false }
    focus = .hide
  }
  private func hide() {
    withAnimation(quiet ? nil : .easeIn(duration: 0.28)) { hidden = true }
    focus = .stage
  }
  private var activeKey: String { "\(generation)-\(running)" }

  private var canvas: some View {
    let layers = outgoing.map { [current, $0] } ?? [current]
    return ZStack {
      ForEach(layers) { layer in
        let previous = layer.held != nil
        TimelineView(
          .animation(minimumInterval: quiet ? 0.2 : 1.0 / 30, paused: previous || !running)
        ) { _ in
          Stage(
            score: layer.words ? layer.score : Score.instrumental,
            time: layer.time(clock.time(at: uptime())), still: quiet,
            design: layer.style, controls: !hidden, settled: !running, overrideMode: layer.view)
        }
        .transition(.identity)
        .opacity(previous && dissolving ? 0 : 1)
        .accessibilityHidden(previous)
      }
    }
    .task(id: generation) {
      guard outgoing != nil else { return }
      do {
        try await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.72)) { dissolving = true }
        try await Task.sleep(for: .milliseconds(760))
        if !Task.isCancelled { outgoing = nil }
      } catch { return }
    }
    .ignoresSafeArea().contentShape(Rectangle())
    #if os(tvOS)
      .focusable(hidden).focused($focus, equals: .stage).focusEffectDisabled()
      .onTapGesture { if hidden { reveal() } }
      .onMoveCommand { _ in if hidden { reveal() } }
      .accessibilityHint("Select to reveal the exhibition controls")
    #else
      .onTapGesture { if hidden { reveal() } else { hide() } }
    #endif
  }

  private func control(_ label: String, _ glyph: String, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      Image(systemName: glyph).font(.system(size: television ? 31 : 18, weight: .medium))
        .frame(width: television ? 66 : 44, height: television ? 60 : 44)
    }.transportStyle().accessibilityLabel(label).help(label)
  }

  private func controls(_ size: CGSize) -> some View {
    let narrow = size.width < 620
    return VStack(spacing: 0) {
      HStack {
        Button("Done", action: leave).tabStyle().frame(minWidth: 50, minHeight: 44).focused(
          $focus, equals: .done)
        Spacer()
        Button {
          writing = true
        } label: {
          Label("Write a line", systemImage: "pencil.line").frame(minHeight: 44)
        }.tabStyle().focused($focus, equals: .write)
      }
      #if os(tvOS)
        .focusSection()
        .onMoveCommand { direction in
          switch direction {
          case .left: focus = .done
          case .right: focus = .write
          case .down: focus = focus == .write ? .hide : .mode
          default: break
          }
        }
      #endif
      Spacer()
      HStack(spacing: 9) {
        if custom == nil {
          Text(String(format: "%02d", index + 1)).monospacedDigit()
          Capsule().frame(width: television ? 54 : 22, height: 1).opacity(0.55)
        }
        Text(piece.title).font(.system(size: television ? 36 : 21, design: .serif).italic())
        if !narrow {
          Spacer()
          Text(mode == .world ? design.pair.world.name : design.pair.gallery.plate.name)
            .opacity(0.86)
        }
      }
      .font(television ? .system(size: 26) : .subheadline)
      .padding(.bottom, television ? 25 : 10).accessibilityElement(children: .combine)
      HStack(spacing: narrow ? 0 : television ? 26 : 10) {
        Button {
          withAnimation(transition) { mode = mode.next }
        } label: {
          Label(mode.rawValue, systemImage: mode.icon)
            .font(television ? .system(size: 31, weight: .medium) : .subheadline.bold())
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(minWidth: narrow ? 76 : 110, minHeight: 44)
        }.tabStyle().focused($focus, equals: .mode).accessibilityLabel("View · " + mode.rawValue)
          .accessibilityHint("Switch to " + mode.next.rawValue)
        if !narrow { Spacer() }
        control("Previous artwork", "chevron.left") { change(-1) }.focused(
          $focus, equals: .previous)
        control(
          clock.paused ? "Resume exhibition" : "Pause exhibition",
          clock.paused ? "play.fill" : "pause.fill", action: toggle
        )
        .focused($focus, equals: .pause)
        control("Next artwork", "chevron.right") { change(1) }.focused($focus, equals: .next)
        if !narrow { Spacer() }
        control(
          words ? "Hide words" : "Show words",
          words ? "text.bubble.fill" : "text.bubble"
        ) { words.toggle() }.focused($focus, equals: .words)
        control("Hide controls", "arrow.up.left.and.arrow.down.right", action: hide)
          .focused($focus, equals: .hide)
      }
      .padding(.horizontal, narrow ? 5 : television ? 34 : 20)
      .padding(.vertical, television ? 14 : 5)
      .background(.black.opacity(0.46), in: Capsule())
      .overlay(Capsule().stroke(ink.opacity(0.22), lineWidth: 1))
      .frame(maxWidth: television ? 1150 : 700)
      #if os(tvOS)
        .focusSection()
        .onMoveCommand { direction in
          let items: [Target] = [.mode, .previous, .pause, .next, .words, .hide]
          let current = items.firstIndex(of: focus ?? .mode) ?? 0
          switch direction {
          case .up: focus = current < 3 ? .done : .write
          case .left: focus = items[max(current - 1, 0)]
          case .right: focus = items[min(current + 1, items.count - 1)]
          default: break
          }
        }
      #endif
    }
    .padding(.horizontal, television ? 60 : narrow ? 12 : 32)
    .padding(.vertical, television ? 25 : size.height < 400 ? 6 : 20)
    .foregroundStyle(ink).shadow(color: .black.opacity(0.6), radius: 6, y: 2)
  }

  private var editor: some View {
    VStack(alignment: .leading, spacing: television ? 36 : 18) {
      Text("Write a line").font(.system(.largeTitle, design: .serif))
      Text("Give the room a few words. Aksara will choose a scene and colours on this device.")
        .fixedSize(horizontal: false, vertical: true)
      TextField("Rain on the last train home", text: $draft)
        #if !os(tvOS)
          .textFieldStyle(.roundedBorder)
        #endif
        .accessibilityLabel("Your words").disabled(rendering)
      Text(
        problem
          ? "Use up to 80 characters of plain text."
          : "Up to 80 characters. Your line stays on this device."
      )
      .font(.callout).foregroundStyle(.secondary)
      HStack {
        Button("Cancel") { writing = false }.tabStyle().frame(minHeight: 44)
        Spacer()
        Button(rendering ? "Composing…" : "Create art") { rendering = true }
          .primaryActionStyle()
          .disabled(rendering || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    .frame(maxWidth: television ? 950 : 510, alignment: .leading)
    .padding(television ? 64 : 26)
    .preferredColorScheme(.dark)
    .task(id: rendering) {
      guard rendering else { return }
      defer { rendering = false }
      guard let art = try? ArtPiece.inscription(draft) else {
        problem = true
        return
      }
      var style = StageDesign(seed: Int(art.score.seed))
      if let result = try? await LocalDirection.shared.read(art.score) { style.interpret(result) }
      guard !Task.isCancelled, writing else { return }
      style.select(art.score.reading, avoiding: [])
      beginChange()
      custom = art
      directed = style
      words = true
      clock = ExhibitionClock(at: uptime())
      writing = false
    }
  }

  var body: some View {
    ZStack {
      paper.ignoresSafeArea()
      canvas
      if !hidden {
        GeometryReader { geo in controls(geo.size) }.transition(.opacity)
      }
    }
    .foregroundStyle(ink).tint(ink).preferredColorScheme(.dark)
    .onChange(of: suspended, initial: true) { clock.suspend(suspended, at: uptime()) }
    .sheet(
      isPresented: $writing,
      onDismiss: {
        draft = ""
        problem = false
        rendering = false
      }
    ) {
      #if os(macOS)
        editor.frame(width: 505)
      #else
        ViewThatFits(in: .vertical) {
          editor
          ScrollView { editor }
        }
      #endif
    }
    #if os(tvOS)
      .onChange(of: hidden) { focus = hidden ? .stage : .hide }
      .onExitCommand { if hidden { reveal() } else { leave() } }
      .onPlayPauseCommand(perform: toggle)
    #elseif os(macOS)
      .onExitCommand { if hidden { reveal() } else { leave() } }
    #endif
    .task { await LetterView.prepare() }
    .task(id: activeKey) {
      guard running, custom == nil else { return }
      let remaining = max(0, piece.score.duration - clock.time(at: uptime()))
      do { try await Task.sleep(for: .microseconds(remaining)) } catch { return }
      guard !Task.isCancelled, running, custom == nil else { return }
      change(1)
    }
  }
}
