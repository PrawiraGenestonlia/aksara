import AksaraKit
import SwiftUI

struct LyricScroll: View {
  let score: Score
  let time: Micros
  let large, motion: Bool
  let accent: Color
  let seek: (Micros) -> Void
  @AppStorage("stagePalette") private var palette = "Auto"
  @AppStorage("customLight") private var custom = ""
  @State private var browsing = false

  var body: some View {
    let active = score.indices(at: time)
    let colors = StageColors(palette, custom: custom, seed: Int(score.seed))
    let focus = active.first ?? score.cues.lastIndex(where: { $0.start <= time }) ?? 0
    GeometryReader { box in
      ScrollViewReader { reader in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(score.cues.indices, id: \.self) { i in
              let cue = score.cues[i]
              let live = active.contains(i)
              Button {
                browsing = false
                seek(cue.start)
              } label: {
                let fraction =
                  !live || !motion ? 0.5 : Double(time - cue.start) / Double(cue.end - cue.start)
                line(cue, active: live)
                  .foregroundStyle(
                    live ? AnyShapeStyle(colors.paint(fraction * 5)) : AnyShapeStyle(ink)
                  )
                  .textRenderer(
                    InkMotion(
                      progress: fraction,
                      amplitude: live && motion && cue.end - cue.start > 1_650_000 ? 4 : 0,
                      reverse: false)
                  )
                  .font(.system(size: large ? 38 : 31, weight: .bold))
                  .tracking(-0.85).lineSpacing(2)
                  .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                  .padding(.vertical, 12).frame(
                    maxWidth: .infinity, minHeight: 48, alignment: .leading
                  )
                  .opacity(live ? 1 : (browsing ? 0.72 : (i < focus ? 0.39 : 0.53)))
                  .scaleEffect(live || !motion ? 1 : 0.955, anchor: .leading)
                  .animation(motion ? .easeOut(duration: 0.22) : nil, value: live)
              }.accessibilityHint("Jump to this line").id(i)
            }
          }.padding(.horizontal, 27).padding(.vertical, box.size.height * 0.42)
        }
        .scrollIndicators(.hidden)
        .mask(
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0), .init(color: .black, location: 0.13),
              .init(color: .black, location: 0.85), .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        )
        .onScrollPhaseChange { _, phase in if phase == .interacting { browsing = true } }
        .onChange(of: focus, initial: true) { old, new in
          guard !browsing else { return }
          withAnimation(motion && abs(new - old) == 1 ? .spring(duration: 0.46, bounce: 0.08) : nil)
          {
            reader.scrollTo(new, anchor: UnitPoint(x: 0.5, y: 0.39))
          }
        }
        .overlay(alignment: .bottomTrailing) {
          if browsing {
            Button {
              browsing = false
              withAnimation(motion ? .spring(duration: 0.4, bounce: 0.08) : nil) {
                reader.scrollTo(focus, anchor: UnitPoint(x: 0.5, y: 0.39))
              }
            } label: {
              Label("Live", systemImage: "waveform").font(.subheadline.bold())
                .padding(.horizontal, 18).frame(height: 44).crystal(Capsule())
            }.padding(.trailing, 24)
          }
        }
      }
    }
  }

  private func line(_ cue: Cue, active: Bool) -> Text {
    guard active && !cue.spans.isEmpty else { return Text(verbatim: cue.text) }
    var words = AttributedString()
    for span in cue.spans {
      var word = AttributedString(span.text)
      word.foregroundColor = time < span.start ? ink.opacity(0.55) : time < span.end ? accent : ink
      words.append(word)
    }
    return Text(words)
  }
}
