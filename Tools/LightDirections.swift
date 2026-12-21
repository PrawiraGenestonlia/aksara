import Foundation
import FoundationModels

@Generable struct Direction {
  @Guide(description: "Choose a hue for a contrasting light accent in degrees.", .range(0...359))
  var hue: Int
  @Guide(description: "Choose movement from 20 almost still to 100 flowing.", .range(20...100))
  var energy: Int
  @Guide(description: "Number of rays or facets in a motif.", .range(3...12))
  var lobes: Int
  @Guide(
    description:
      "Choose one visual composition. 0 tide, 1 halo, 2 silk, 3 prism, 4 mist, 5 grain.",
    .range(0...5))
  var geometry: Int
  @Guide(
    description:
      "Choose a typeface attitude. 0 spaced, 1 light, 2 medium, 3 close set.",
    .range(0...3))
  var type: Int
}

@main struct Directions {
  static func main() async throws {
    guard case .available = SystemLanguageModel.default.availability else {
      throw CocoaError(.featureUnsupported)
    }
    let scenes = [
      "The last strip of light on dark water", "Brushed silk caught in a draught",
      "An amber reflection on a midnight train", "Fog rolling over a lunar ridge",
      "Faint blue caustics in a deep lagoon", "Rain on a quiet window after midnight",
      "Folds in a sheet of translucent ice", "Dawn in an empty greenhouse",
      "A ribbon of light under a bridge", "Violet glass seen through sea mist",
      "Dust suspended above a turntable", "Slow trails in the polar sky",
    ]
    for scene in scenes {
      let session = LanguageModelSession(
        model: SystemLanguageModel.default,
        instructions:
          "Design a restrained, slow typographic film with natural light. Interpret this original visual concept."
      )
      let recipe = try await session.respond(to: scene, generating: Direction.self).content
      print("\(recipe.hue),\(recipe.energy),\(recipe.lobes),\(recipe.geometry),\(recipe.type)")
    }
  }
}
