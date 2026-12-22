import AksaraKit

/// Stable World IDs also identify the matching Gallery print.
struct ScenePair: Sendable, Equatable {
  let world: LyricWorld
  let gallery: Edition
  let motif: SongReading.Mood
  let valence: Double
  let description: String
  var id: Int { world.rawValue }
  // Preserve the original World lighting, pigments and typography when
  // giving the six formerly shared prints their own Gallery identities.
  var worldPrint: Edition {
    switch id {
    case 8: .tower
    case 23: .fire
    case 44: .sound
    case 45: .frond
    case 47: .tide
    case 58: .balance
    default: gallery
    }
  }
  var title: String { gallery.plate.name + "  ↔  " + world.name }
  private init(
    _ id: Int, _ gallery: Edition, _ motif: SongReading.Mood, _ warmth: Int, _ text: String
  ) {
    world = LyricWorld(rawValue: id)!
    self.gallery = gallery
    self.motif = motif
    valence = Double(warmth) / 100
    description = text
  }

  static func pinned(_ id: Int) -> Self? {
    all.indices.contains(id) ? all[id] : nil
  }
  static func primary(_ gallery: Edition) -> Self {
    primaryPairs[gallery.rawValue]
  }
  private static let primaryPairs = Edition.allCases.map { scene in
    all.first { $0.gallery == scene }!
  }

  // A specific place is stronger evidence than a shared adjective. The
  // first choice is literal. Alternate pairs carry related materials.
  static func settings(_ setting: LyricContext.Setting) -> [Int] {
    switch setting {
    case .railway: [7, 50, 11]
    case .rain: [48, 7, 50]
    case .harbour: [1, 4, 3, 5]
    case .coast: [0, 2, 4, 3]
    case .moon: [1, 24, 17]
    case .flowers: [13, 12, 17]
    case .skyline: [6, 50, 7, 53]
    case .lanterns: [9, 40, 12]
    case .dancing: [21, 19, 22]
    case .theatre: [20, 18]
    case .stage: [18, 20, 22]
    case .mountains: [38, 36, 37, 41]
    case .forest: [15, 14, 51]
    case .winter: [36, 40, 38]
    case .flight: [53, 56, 55, 16]
    case .photograph: [4, 52]
    case .room: [52, 48, 49]
    case .waves: [3, 1, 5, 44, 0]
    case .desert: [30, 32, 34, 31, 19]
    case .fireflies: [12, 17]
    case .stars: [39, 29, 25, 27]
    case .dawn: [0, 54, 49]
    case .undead: [23]
    case .dystopia: [8]
    case .cinema: [60, 4, 52]
    case .sanctuary: [61, 31, 17]
    case .orchard: [62, 15, 16]
    case .motorway: [63, 10, 11]
    case .fireworks: [64, 9, 21]
    }
  }
  private var signature: Bool {
    switch id {
    case 2, 4, 7, 9, 13, 20, 37, 39, 45, 54: true
    default: false
    }
  }
  // Two different images can express the same feeling. Jointly rank the
  // print, emotional tone and the physical setting using the same lyric reading.
  func affinity(_ analysis: ArtReading) -> Double {
    let plate = gallery.plate
    let mood = analysis.theme
    let alignment =
      mood == motif && mood == plate.mood
      ? 0.99 : mood == motif ? 0.76 : mood == plate.mood ? 0.63 : 0
    let polarity = analysis.sentiment
    let distance = abs(valence - polarity)
    let tone = (0.24 - distance) * (0.28 + min(0.87, abs(polarity) * 2))
    let family = analysis.group == gallery.group ? 0.37 : 0
    let semantic = analysis.similarity.indices.contains(id) ? analysis.similarity[id] : 0
    // A scenic noun must not reverse a passage's emotional direction.
    let conflict = polarity * valence < -0.075 ? 1.15 * distance : 0
    let placement = analysis.setting.indices.contains(id) ? analysis.setting[id] : 0
    let preferred = signature && (alignment > 0 || placement > 0.2) ? 0.23 : 0
    return alignment + tone + family + semantic + placement + preferred - conflict
  }

  static let all: [ScenePair] = [
    ScenePair(
      0, .solstice, .water, 40,
      "The sun is sinking on a warm beach and we watch the waves together."),  // Afterglow Beach
    ScenePair(
      1, .sea, .water, -25, "Moonlight on the water, boats in a quiet harbour as the city sleeps."),  // Midnight Harbour
    ScenePair(2, .tiles, .warmth, 65, "Dancing on a tropical beach with bare feet in the sand."),  // Palm Cove
    ScenePair(3, .tide, .water, -62, "A distant lighthouse, waiting for a lost love to sail home."),  // Lighthouse Bay
    ScenePair(
      4, .riso, .longing, -48, "Alone on the pier at dusk, an old photograph of us fading."),  // The Jetty
    ScenePair(5, .contours, .water, 18, "Sailing from island to island across a turquoise sea."),  // Island Chain
    ScenePair(6, .lens, .city, 27, "Racing under neon signs, headlights on wet city streets."),  // Neon Avenue
    ScenePair(7, .bokeh, .longing, -55, "Missing the last tram home in a city full of strangers."),  // Last Tram
    ScenePair(8, .fault, .force, -88, "A ruined city in flames, sirens, chaos and fear."),  // Sector Nine
    ScenePair(
      9, .fan, .warmth, 50, "Lanterns glow in the street as friends arrive for a celebration."),  // Lantern Gate
    ScenePair(10, .hall, .city, 4, "Driving fast into a dark tunnel with no end in sight."),  // Blue Tunnel
    ScenePair(11, .stairs, .flight, -20, "Leaving town tonight, a road to somewhere new."),  // Departure Lane
    ScenePair(
      12, .bloom, .warmth, 48, "Falling in love under the summer stars in a garden of fireflies."),  // Firefly Garden
    ScenePair(
      13, .branch, .longing, -21, "Goodbye in spring, pink petals falling softly to the ground."),  // Cherry Blossom
    ScenePair(
      14, .frond, .earth, 8, "A secluded path, wind rustling through bamboo and green leaves."),  // Bamboo Walk
    ScenePair(
      15, .forest, .earth, 23, "Walking beneath the pines as sunlight breaks through the forest."),  // Sunlit Pines
    ScenePair(16, .seeds, .flight, 39, "Floating away like seeds in the gentle summer breeze."),  // Pollen Drift
    ScenePair(
      17, .lotus, .quiet, 9, "Meditating in stillness by a pond, flowers resting on the surface."),  // Lotus Pond
    ScenePair(
      18, .vinyl, .force, 32, "The crowd is singing and the band is playing louder on stage."),  // The Main Stage
    ScenePair(19, .collage, .force, 42, "Dancing all night in the desert heat under the open sky."),  // Desert Festival
    ScenePair(20, .window, .longing, -10, "A curtain rises and a lonely singer takes the stage."),  // Velvet Theatre
    ScenePair(
      21, .dots, .warmth, 67, "Dancing together under a disco ball, a party that never ends."),  // Mirror Ball
    ScenePair(
      22, .scan, .force, 25, "Bass pounding, flashing lights, losing control in a crowded club."),  // Laser Hall
    ScenePair(
      23, .staticPrint, .force, -99, "The dead rise again, a nightmare at the end of the world."),  // Last Broadcast
    ScenePair(24, .phases, .quiet, -9, "Looking up at the moon in the silence of the night."),  // Lunar Surface
    ScenePair(
      25, .saturn, .night, 4, "Spinning in orbit through cold rings of ice around a planet."),  // Rings of Ice
    ScenePair(26, .prism, .force, -46, "Darkness swallowing the sun, the world falling apart."),  // Total Eclipse
    ScenePair(
      27, .aurora, .night, 36, "Dancing lights in the northern sky, a dream in waves of colour."),  // Northern Lights
    ScenePair(
      28, .mirror, .night, -34, "Looking down on the Earth through a window, alone in space."),  // Station Window
    ScenePair(
      29, .meteor, .flight, 31, "Shooting stars across the midnight sky, make a wish and fly."),  // Meteor Shower
    ScenePair(30, .print, .quiet, -4, "Wind shaping ripples in the sand, silence in the desert."),  // Wind Carved
    ScenePair(31, .arcade, .earth, 3, "Ancient stone temples and the passage of time."),  // Valley of Kings
    ScenePair(32, .fire, .earth, 1, "Dusty red hills and a dry desert valley in the burning heat."),  // Red Mesa
    ScenePair(33, .sound, .flight, 8, "Spinning in the wind, running free across open fields."),  // Wind Farm
    ScenePair(34, .sands, .earth, -25, "A lonely cactus on a desert road, thirsty for rain."),  // Cactus Ridge
    ScenePair(
      35, .tower, .force, -28, "Standing tall like an immovable rock, power against the world."),  // The Monolith
    ScenePair(
      36, .snow, .longing, -37, "Snow falling on the mountains, cold and lonely without you."),  // First Snow
    ScenePair(
      37, .balance, .flight, 7, "Suspended high above the mountains, swaying slowly in the air."),  // Cable Car
    ScenePair(
      38, .mountain, .quiet, -3, "Clear blue water in a silent lake between the mountains."),  // Glacier Lake
    ScenePair(
      39, .constellation, .night, 7, "Watching the stars in the dark sky, dreaming of the universe."
    ),  // The Observatory
    ScenePair(40, .twin, .warmth, 67, "You are finally home, a warm light in the winter night."),  // Winter Village
    ScenePair(41, .knots, .force, -14, "Holding on tight, crossing a bridge over a deep valley."),  // Suspension Bridge
    ScenePair(42, .glass, .water, 29, "Diving under the waves, bright colours of a coral reef."),  // Coral Shelf
    ScenePair(43, .jelly, .water, 4, "Ghostly jellyfish glowing and drifting in the depths."),  // Sea Nettles
    ScenePair(44, .sonar, .water, -4, "A whale sings a low song in the vast blue ocean."),  // Whale Passage
    ScenePair(
      45, .ribbons, .water, 2, "Seaweed swaying gently with the tide, sunlight underwater."),  // Kelp Forest
    ScenePair(46, .grid, .water, -26, "Sinking into a forgotten city beneath the sea."),  // Sunken Temple
    ScenePair(
      47, .sink, .longing, -71, "Drowning, falling deeper into darkness, a faint light below."),  // Abyssal Light
    ScenePair(48, .rain, .water, -30, "Alone at the window as the rain falls on the city."),  // Rainy Loft
    ScenePair(49, .rosette, .warmth, 50, "A table for two, falling in love over coffee at sunset."),  // Café at Dusk
    ScenePair(50, .skyline, .city, -23, "Watching city lights from the last train at night."),  // Night Express
    ScenePair(
      51, .silk, .quiet, 21, "A sunlit room full of plants, light filtering through glass."),  // Glasshouse
    ScenePair(
      52, .blind, .longing, -61, "An empty room, missing you, memories through the blinds."),  // Motel Blinds
    ScenePair(
      53, .spiral, .night, -18, "Flying over sleeping cities by night, lights below the clouds."),  // Red Eye
    ScenePair(54, .cloud, .warmth, 60, "Rising into a warm golden sky, happy and in love."),  // Balloon Valley
    ScenePair(55, .folds, .flight, 57, "Colourful kites flying high and free in a summer breeze."),  // Kite Festival
    ScenePair(56, .dust, .flight, 17, "Flying away, a trail of white across the sky."),  // Vapour Trails
    ScenePair(57, .birds, .flight, 9, "Birds spreading their wings, flying south for the winter."),  // The Migration
    ScenePair(58, .levity, .quiet, 15, "Dreaming of drifting weightlessly above the clouds."),  // Floating Islands
    ScenePair(
      59, .pendulum, .force, -65, "Anger rising like a storm, thunder and lightning crashing down."),  // Thunderhead
    ScenePair(
      60, .emulsion, .longing, -42,
      "Rewind the film of our lives, a faded movie of the love we left behind."),
    ScenePair(
      61, .lancet, .quiet, 6,
      "A quiet prayer in a cathedral, voices rising into the stained glass light."),
    ScenePair(
      62, .harvest, .earth, 51,
      "Growing up in the orchards, sunshine on the fruit, a harvest of new beginnings."),
    ScenePair(
      63, .velocity, .city, -12,
      "Foot on the gas, driving down the highway, chasing headlights through midnight rain."),
    ScenePair(
      64, .jubilee, .warmth, 88,
      "Fireworks light up the bay, raise a glass to our victory, a joyful new year together."),
  ]
}
