import AksaraKit
import SwiftUI

enum Composition: Sendable { case left, right, stack, verse, line, column }

enum Edition: Int, CaseIterable, Sendable {
  case solstice
  case twin
  case saturn
  case phases
  case constellation
  case meteor
  case mountain
  case sea
  case sands
  case forest
  case skyline
  case birds
  case arcade
  case tower
  case blind
  case stairs
  case window
  case hall
  case vinyl
  case folds
  case fan
  case tiles
  case collage
  case riso
  case bloom
  case seeds
  case branch
  case jelly
  case frond
  case lotus
  case prism
  case glass
  case bokeh
  case silk
  case lens
  case mirror
  case contours
  case rosette
  case knots
  case sound
  case print
  case balance
  case dots
  case grid
  case dust
  case scan
  case spiral
  case pendulum
  case rain
  case snow
  case aurora
  case fire
  case cloud
  case tide
  case fault
  case staticPrint
  case sonar
  case ribbons
  case sink
  case levity
  case emulsion
  case lancet
  case harvest
  case velocity
  case jubilee
  struct Plate: Sendable {
    let name: String
    let mood: SongReading.Mood
    let pace: Double
    let pigments: [Int]
    let layout: Composition
    init(
      _ name: String, _ mood: SongReading.Mood, _ pace: Double, _ pigments: [Int],
      _ layout: Composition
    ) {
      self.name = name
      self.mood = mood
      self.pace = pace
      self.pigments = pigments
      self.layout = layout
    }
  }
  private static let plates: [Plate] = [
    Plate("Last Sun", .earth, 0.25, [0x1b1721, 0x873f41, 0xff7347, 0xffe8a0], .left),
    Plate("Double Exposure", .warmth, 0.43, [0x200e25, 0xb84358, 0xe6735f, 0xf4c1b5], .stack),
    Plate("Gold Orbit", .night, 0.47, [0x11121e, 0x604380, 0xe4a658, 0xfff3cf], .right),
    Plate("Moon Calendar", .quiet, 0.16, [0x091323, 0x204267, 0x9bb0c6, 0xf6ebcd], .line),
    Plate("Celestial Chart", .night, 0.30, [0x0b0c23, 0x2b339c, 0x6ca9ed, 0xffeeac], .column),
    Plate("Halley", .flight, 0.82, [0x110c2c, 0x55257e, 0xe55595, 0xffb8c0], .left),
    Plate("Blue Distance", .quiet, 0.15, [0x071520, 0x165565, 0x70afb4, 0xf5d5ab], .verse),
    Plate("Broken Moon", .water, 0.24, [0x09142b, 0x284885, 0xef8771, 0xffc993], .left),
    Plate("Ochre Valley", .earth, 0.39, [0x311421, 0xa23c26, 0xf5a24a, 0xffe6af], .right),
    Plate("Black Pines", .earth, 0.26, [0x061d1b, 0x1d605c, 0x68ae8d, 0xf5e5be], .verse),
    Plate("Midnight Train", .city, 0.61, [0x0b1024, 0x33326c, 0xfc655a, 0xffc467], .column),
    Plate("Wild Geese", .flight, 0.37, [0xf6e7ce, 0xd99370, 0x9c302d, 0x172639], .right),
    Plate("Portico", .quiet, 0.28, [0x271512, 0x8f4432, 0xca7454, 0xf4dfb5], .left),
    Plate("Red Monument", .force, 0.74, [0x1b111e, 0x6c1840, 0xf3402e, 0xffb365], .right),
    Plate("Afternoon Blinds", .longing, 0.27, [0x251719, 0x7c4530, 0xcd784b, 0xffe1a1], .verse),
    Plate("Stairwell", .city, 0.53, [0x0d1322, 0x424577, 0x927daa, 0xf7ac80], .left),
    Plate("Clerestory", .warmth, 0.33, [0x150c27, 0x3d3290, 0xf3607a, 0xffe679], .column),
    Plate("Infinity Hall", .city, 0.86, [0x040e1d, 0x113b53, 0x22bcb9, 0xb7ffdf], .line),
    Plate("Dub Plate", .city, 0.72, [0x14101a, 0x533057, 0xf54b52, 0xffe38a], .left),
    Plate("Origami", .flight, 0.57, [0xe4efea, 0x82b3b5, 0x216789, 0xf54b42], .right),
    Plate("Paper Fan", .earth, 0.41, [0x250e18, 0x8d2644, 0xfe5738, 0xffb874], .left),
    Plate("Bossa Nova", .warmth, 0.68, [0xf4e5c3, 0xd29b50, 0xef5734, 0x1e5c60], .stack),
    Plate("Cut Paper", .force, 0.71, [0xe5d6ca, 0xbb918f, 0x212743, 0xff4937], .column),
    Plate("Ink Register", .longing, 0.45, [0xf1dfbc, 0xe2a55c, 0xcc363c, 0x294777], .verse),
    Plate("Night Peony", .warmth, 0.34, [0x1b0921, 0x77205f, 0xde4981, 0xffd2ac], .left),
    Plate("Dandelion", .flight, 0.44, [0x071a28, 0x164652, 0x70bfa6, 0xf9df8c], .right),
    Plate("Plum Blossom", .longing, 0.19, [0xf6e4dc, 0xcca4ac, 0xb53754, 0x371c34], .column),
    Plate("Sea Lanterns", .water, 0.35, [0x030f29, 0x122c7c, 0x17bece, 0xf7b4ed], .left),
    Plate("Palm House", .earth, 0.49, [0x071b19, 0x104839, 0x47b38c, 0xe7ca76], .stack),
    Plate("Floating Garden", .quiet, 0.18, [0x08232b, 0x23555a, 0x6daf90, 0xf99b9b], .right),
    Plate("Spectral Split", .force, 0.66, [0x121224, 0x384783, 0xee4c66, 0xffd650], .right),
    Plate("Soap Films", .water, 0.42, [0x06172c, 0x254663, 0x45d7e2, 0xffa8c1], .verse),
    Plate("Late Taxi", .longing, 0.32, [0x200f1c, 0x702534, 0xf4884c, 0x82dacf], .line),
    Plate("Iridescent Veil", .quiet, 0.31, [0x081323, 0x294d76, 0x1bd8bd, 0xffca81], .stack),
    Plate("Fresnel", .city, 0.59, [0x130b20, 0x572369, 0xc465ed, 0xffc2e3], .left),
    Plate("Afterimage", .night, 0.50, [0x090e2d, 0x293388, 0xf35088, 0x97d7ff], .column),
    Plate("Archipelago", .water, 0.34, [0x0e2228, 0x1e5f68, 0x80bc9f, 0xf5d27e], .right),
    Plate("Guilloché", .warmth, 0.48, [0x201326, 0x692951, 0xd67a96, 0xf9c683], .left),
    Plate("Double Knot", .force, 0.78, [0x091028, 0x2350ab, 0x40efd0, 0xffee96], .stack),
    Plate("Sine Choir", .flight, 0.70, [0x091723, 0x15596e, 0x54dadc, 0xffa16e], .line),
    Plate("Sand Garden", .quiet, 0.21, [0xefe5ce, 0xc3a987, 0x8d6147, 0x262927], .right),
    Plate("Mobile", .quiet, 0.26, [0xe5e1d0, 0x84a69f, 0x246067, 0xd75829], .left),
    Plate("Pointillist", .force, 0.79, [0x0c0920, 0x503484, 0xe05585, 0xffab65], .line),
    Plate("Silicon Lake", .water, 0.58, [0x021622, 0x12676d, 0x4ae5c7, 0xf2fdcd], .verse),
    Plate("Solar Wind", .flight, 0.72, [0x1a1013, 0x953c1e, 0xfb9532, 0xfff0b7], .column),
    Plate("Light Organ", .city, 0.83, [0x0f0c25, 0x453192, 0xff5582, 0x85ebeb], .stack),
    Plate("Milky Way", .night, 0.44, [0x090923, 0x38246e, 0xaa7aff, 0x73e4fa], .right),
    Plate("Phase Shift", .force, 0.88, [0x121415, 0x354045, 0xcd8852, 0xffdf97], .left),
    Plate("Rain on Glass", .water, 0.39, [0x041324, 0x204966, 0x93c6db, 0xffb78d], .verse),
    Plate("First Snow", .longing, 0.20, [0xdce8eb, 0x7691b2, 0x375576, 0x192938], .stack),
    Plate("Northern Light", .night, 0.32, [0x051328, 0x203e81, 0x22dfa6, 0xc8f496], .line),
    Plate("Embers", .force, 0.67, [0x1c080f, 0x7e1332, 0xfc4d2d, 0xffd062], .right),
    Plate("Apricot Sky", .warmth, 0.29, [0xe8c7c5, 0xcb8685, 0xf99e62, 0x533962], .column),
    Plate("Undertow", .longing, 0.33, [0x091421, 0x25416c, 0x7296bd, 0xf2b978], .verse),
    Plate("Fault Line", .force, 0.78, [0x1b1116, 0x622427, 0xf84934, 0xf6c299], .right),
    Plate("Dead Air", .force, 0.84, [0x0d121e, 0x293849, 0xe07141, 0xd5f8f5], .column),
    Plate("Echolocation", .water, 0.24, [0x051629, 0x164567, 0x4ed5de, 0xaceaff], .right),
    Plate("Sea Silk", .water, 0.32, [0x061e26, 0x126456, 0x9fce53, 0xe4df87], .stack),
    Plate("Blue Hole", .longing, 0.19, [0x070919, 0x1c234e, 0x524cc3, 0x82d9ff], .left),
    Plate("Weightless", .quiet, 0.21, [0xe3dbce, 0xa595ad, 0x595c86, 0x78463d], .verse),
    Plate("Film Burn", .longing, 0.28, [0x211112, 0x81372f, 0xff9c54, 0xffdca3], .left),
    Plate("Rose Window", .quiet, 0.22, [0x070f28, 0x3b3287, 0xd6689a, 0xffb849], .stack),
    Plate("First Harvest", .earth, 0.37, [0xecd6ac, 0xb77940, 0x875834, 0x485336], .right),
    Plate("Overdrive", .city, 0.83, [0x080e19, 0x203a6a, 0xf53b34, 0x5fd2eb], .line),
    Plate("Starburst", .warmth, 0.7, [0x230f2a, 0x703166, 0xff7265, 0xffcd63], .verse),
  ]
  var plate: Plate { Self.plates[rawValue] }
  var group: Int {
    // New plates belong to existing semantic families in the on-device model.
    switch self {
    case .fault: 2
    case .staticPrint, .velocity, .jubilee: 7
    case .sonar: 6
    case .ribbons, .harvest: 4
    case .sink, .lancet: 5
    case .levity: 1
    case .emulsion: 3
    default: rawValue / 6
    }
  }
  static let groups = [
    "Celestial", "Landscapes", "Architecture", "Prints", "Botanical", "Optics", "Linework",
    "Kinetic", "Weather",
  ]
  var daylight: Bool { (plate.pigments[0] >> 16) > 185 }
}
