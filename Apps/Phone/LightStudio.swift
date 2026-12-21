import FoundationModels
import SwiftUI

@available(iOS 26.0, *)
@Generable
private struct LightRecipe {
  @Guide(
    description: "Deep background color as hue degrees, 0 red, 120 green, 240 blue.",
    .range(0...359))
  var background: Int
  @Guide(description: "Vivid complementary color as hue degrees.", .range(0...359))
  var glow: Int
  @Guide(description: "Bright contrasting highlight as hue degrees.", .range(0...359))
  var highlight: Int
}

struct LightStudio: View {
  @AppStorage("stagePalette") private var palette = "Auto"
  @AppStorage("customLight") private var custom = ""
  @State private var prompt = ""
  @State private var request: String?
  @State private var message = ""

  var body: some View {
    Section("Stage lighting") {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
          ForEach(StageColors.names + (custom.isEmpty ? [] : ["Custom"]), id: \.self) { name in
            let colors = StageColors(name, custom: custom, seed: 1)
            Button {
              request = nil
              message = ""
              palette = name
            } label: {
              VStack(spacing: 8) {
                Circle().fill(
                  AngularGradient(
                    colors: [colors.core, colors.flame, colors.ice, colors.core], center: .center)
                )
                .frame(width: 44, height: 44)
                .overlay {
                  if name == palette {
                    Image(systemName: "checkmark").font(.headline).shadow(radius: 3)
                  }
                }
                .overlay(
                  Circle().stroke(.white.opacity(name == palette ? 0.9 : 0.16), lineWidth: 2))
                Text(name).font(.caption.weight(.medium))
              }.frame(minWidth: 54)
            }.buttonStyle(TouchDown()).accessibilityAddTraits(name == palette ? .isSelected : [])
          }
        }.padding(3)
      }
      if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability {
        TextField("Describe a scene, like neon rain in Tokyo", text: $prompt, axis: .vertical)
          .lineLimit(1...3).disabled(request != nil)
        if request != nil {
          HStack {
            ProgressView()
            Spacer()
            Button("Cancel") { request = nil }
          }
        } else {
          Button {
            request = String(prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
          } label: {
            Label("Create palette on iPhone", systemImage: "sparkles")
          }.disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        Text(
          message.isEmpty
            ? "Apple Intelligence uses only your description. Music and lyrics stay outside the model."
            : message
        )
        .font(.footnote).foregroundStyle(.secondary)
      } else {
        Text(
          "Custom palettes need Apple Intelligence enabled and its on-device model ready. Presets work offline."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
    }.task(id: request) {
      guard let request, #available(iOS 26.0, *) else { return }
      do {
        let model = LanguageModelSession(
          model: SystemLanguageModel.default,
          instructions:
            "Design a rich three-color palette for a light installation. Interpret the scene as colors. Vary the hues to maintain vivid separation."
        )
        let response = try await model.respond(to: request, generating: LightRecipe.self)
        try Task.checkCancellation()
        let light = response.content
        custom = "\(light.background),\(light.glow),\(light.highlight)"
        palette = "Custom"
        message = "Custom lighting applied to Stage."
        prompt = ""
      } catch {
        guard !Task.isCancelled else { return }
        message = "Couldn’t create this palette. Try a different description or choose a preset."
      }
      self.request = nil
    }
  }
}
