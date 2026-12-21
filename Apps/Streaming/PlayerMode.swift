import AksaraKit
import SwiftUI

extension RoomMode {
  var icon: String {
    switch self {
    case .gallery: "photo"
    case .world: "globe.americas"
    case .midnight: "moon.stars"
    }
  }
}
#if DEBUG && (targetEnvironment(simulator) || REHEARSAL)
  #if REHEARSAL
    let previewArguments = CommandLine.arguments.contains("--proof") ? CommandLine.arguments : [
      "--proof", "--preview-library", "--idle", "--initial-gallery", "--intro",
    ]
  #else
    let previewArguments = CommandLine.arguments
  #endif
  enum ScenePreview {
    // Original cues solely for reproducible motion studies, no Spotify playback.
    // Three live playback failure shapes. Long connected sentences, short
    // replies and Indonesian refrains. Only original text is used in the film.
    static let fieldStudy = try? Importer.read(
      """
      [00:00.55]Each night
      [00:03.70]I climb above the station where the cold sky bends into the sea
      [00:09.80]Hold the horizon
      [00:13.40]between your hands
      [00:16.80]
      [00:18.00]Under the boards
      [00:21.30]I hear the tide come in and take the weight off my shoulders
      [00:26.90]Hold the horizon
      [00:30.50]between your hands
      [00:33.80]
      [00:35.00]Perlahan
      [00:38.20]Langit membuka satu demi satu jendela
      [00:42.80]Angin membawaku pulang (pulang)
      [00:46.70]微光  穿過  清晨的薄霧
      [00:50.30]Perlahan
      [00:54.00]
      """, duration: 55_000_000)
    static let study = try? Importer.read(
      """
      [00:00.35]The night train
      [00:04.00]燈火落在水面上
      [00:08.00]Open the window
      [00:12.00]Carry the light
      [00:16.00]in the half dark
      [00:20.00]
      [00:23.00]海風穿過舊街
      [00:27.00]Carry the light
      [00:31.00]in the half dark
      [00:35.00]One last glimmer
      [00:39.00]
      """, duration: 41_000_000)

    static let intermission = try? Importer.read(
      """
      [00:00]Under the bridge
      [00:02]
      [00:15]A single light
      [00:18]opens on the water
      """, duration: 20_000_000)

    static let sample = try? Importer.read(
      """
      [00:01.20]Lights in the shallows
      [00:05.00]遠方  月光落在海面上
      [00:09.20]Breathe it in
      [00:12.80]Leave a light
      [00:16.30]Carry me home
      [00:20.00]
      [00:22.40]一葉輕舟
      [00:26.60]In the quiet
      [00:30.00]Wait for the tide
      [00:33.50]Leave a light
      [00:37.00]Carry me home
      [00:41.50]The sky unfolds
      [00:46.00]
      """, duration: 49_000_000)
  }
#endif
