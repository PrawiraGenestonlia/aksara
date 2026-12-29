import AksaraKit
import MetalKit
import SwiftUI

#if os(macOS)
  typealias SurfaceBridge = NSViewRepresentable
#else
  typealias SurfaceBridge = UIViewRepresentable
#endif

struct KineticType: SurfaceBridge {
  let score: Score
  let active: Int?
  let time: Micros
  let style: StageDesign
  let colors: StageColors
  let mode: RoomMode
  let controls: Bool
  let large: Bool
  let settled: Bool
  let still: Bool
  let world: LyricWorld
  @Binding var failedCue: String?

  #if os(macOS)
    func makeNSView(context: Context) -> LetterView { LetterView() }
    func updateNSView(_ view: LetterView, context: Context) { view.update(self) }
  #else
    func makeUIView(context: Context) -> LetterView { LetterView() }
    func updateUIView(_ view: LetterView, context: Context) { view.update(self) }
  #endif
}

@MainActor final class LetterView: MTKView {
  nonisolated private struct Pipeline: Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let environment: MTLRenderPipelineState?
    #if os(tvOS)
      let scenery, finish: MTLRenderPipelineState?
    #endif
    let ink, cloud, veil, soften, vertical, light, wisps, threads,
      connectingLight: MTLRenderPipelineState
    init?() {
      guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary(),
        let queue = device.makeCommandQueue()
      else { return nil }
      self.device = device
      self.queue = queue
      func create(_ name: String, vertex: String? = nil, mono: Bool = false)
        -> MTLRenderPipelineState?
      {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: (vertex ?? name) + "Vertex")
        d.fragmentFunction = library.makeFunction(name: name + "Fragment")
        let color = d.colorAttachments[0]!
        color.pixelFormat = mono ? .r8Unorm : .bgra8Unorm
        color.isBlendingEnabled = !["environment", "scenery", "finishStage"].contains(name)
        if name == "scenery" {
          d.colorAttachments[1].pixelFormat = .bgra8Unorm
          d.colorAttachments[2].pixelFormat = .rg16Unorm
        }
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try? device.makeRenderPipelineState(descriptor: d)
      }
      guard let ink = create("letter"), let cloud = create("constellation"),
        let veil = create("silhouette", vertex: "letter", mono: true),
        let soften = create("soften", vertex: "plane", mono: true),
        let vertical = create("verticalBloom", vertex: "plane", mono: true),
        let light = create("lamp", vertex: "plane"),
        let threads = create("thread"), let wisps = create("evaporation"),
        let connectingLight = create("connection")
      else { return nil }
      #if os(tvOS)
        scenery = create("scenery", vertex: "plane")
        finish = create("finishStage", vertex: "plane")
      #endif
      environment = create("environment", vertex: "plane")
      self.veil = veil
      self.soften = soften
      self.vertical = vertical
      self.light = light
      self.wisps = wisps
      self.threads = threads
      self.connectingLight = connectingLight
      self.ink = ink
      self.cloud = cloud
    }
  }
  // First-use shader compilation can block the entire welcome screen. Share a
  // single background build and keep native typesetting available immediately.
  private static let preparation = Task.detached(priority: .userInitiated) { Pipeline() }
  private static var engine: Pipeline?
  static var available: Bool { engine != nil }
  @discardableResult static func prepare() async -> Bool {
    if engine == nil { engine = await preparation.value }
    return available
  }
  private struct Stamp: Equatable {
    let seed: Int, edition: Int, world: Int, score: UInt8, interpretation: Int?
    let wide: Int, high: Int
    let mode: RoomMode
    let controls, large: Bool
  }
  private struct Sheet {
    let cue: Cue
    let image: PrintedPhrase
  }
  private var cache = [Int: Sheet]()
  private var stamp: Stamp?
  private var silhouette, diffuse, projection: MTLTexture?
  #if os(tvOS)
    private struct Plates {
      let scene, ink, uv: MTLTexture
      init?(_ device: MTLDevice, _ width: Int, _ height: Int) {
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
          let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
          desc.storageMode = .private
          desc.usage = [.renderTarget, .shaderRead]
          return device.makeTexture(descriptor: desc)
        }
        guard let a = texture(.bgra8Unorm), let b = texture(.bgra8Unorm),
          let c = texture(.rg16Unorm)
        else { return nil }
        scene = a
        ink = b
        uv = c
      }
      func renderPass() -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        for (slot, map) in [scene, ink, uv].enumerated() {
          let a = pass.colorAttachments[slot]!
          a.texture = map
          a.loadAction = .dontCare
          a.storeAction = .store
        }
        return pass
      }
    }
    private var plates: Plates?
    private var budget = StageBudget()
    private let pending = DispatchSemaphore(value: 2)
  #endif
  private var state: KineticType?
  private var reported = false
  private var unsupported = [Int: Cue]()
  private typealias V = SIMD4<Float>
  private struct Uniforms {
    var screen, timing, behavior, paint, accent, light, camera, rhythm, focus, joins,
      fold: SIMD4<Float>
  }

  init() {
    super.init(frame: .zero, device: Self.engine?.device)
    colorPixelFormat = .bgra8Unorm
    #if os(macOS)
      colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    #else
      (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    #endif
    clearColor = MTLClearColorMake(0, 0, 0, 0)
    framebufferOnly = true
    isPaused = true
    enableSetNeedsDisplay = true
    #if os(macOS)
      wantsLayer = true
      layer?.isOpaque = false
    #else
      isOpaque = false
      backgroundColor = .clear
      layer.isOpaque = false
      isUserInteractionEnabled = false
    #endif
  }
  required init(coder: NSCoder) { fatalError("Created by SwiftUI") }
  func update(_ frame: KineticType) {
    state = frame
    #if os(macOS)
      needsDisplay = true
    #else
      setNeedsDisplay()
    #endif
  }
  private func fail(_ state: KineticType) {
    guard !reported else { return }
    reported = true
    if let i = state.active {
      Task { @MainActor in state.failedCue = state.score.cues[i].text }
    } else {
      reported = false
    }
  }
  private func phrase(_ i: Int, _ state: KineticType, _ gpu: Pipeline) -> PrintedPhrase? {
    let score = state.score
    guard score.cues.indices.contains(i) else { return nil }
    let cue = score.cues[i]
    if let saved = cache[i], saved.cue == cue { return saved.image }
    guard unsupported[i] != cue, Choreography.eligible(cue) else { return nil }
    let seed = state.style.seed + state.style.edition.rawValue * 127
    let role = score.journey.lines[i]
    let reading = state.style.analysis
    let mood = reading.flatMap { $0.lines.indices.contains(i) ? $0.lines[i] : nil }
    let warmth = reading.map { $0.feeling.indices.contains(i) ? $0.feeling[i] : 0 } ?? 0
    let plan = Choreography(
      cue: cue, line: score.reading.lines[i], section: role,
      previous: i > 0 ? score.cues[i - 1].text : nil, seed: seed, theme: mood, sentiment: warmth)
    let design = Typesetter(
      cue: cue, plan: plan, section: role, extent: bounds.size, large: state.large,
      controls: state.controls, mode: state.mode, seed: seed, edition: state.style.edition,
      accent: score.journey.accents[i], place: state.mode == .world ? state.world.rawValue : -1)
    guard let image = PrintedPhrase(design, device: gpu.device) else {
      unsupported[i] = cue
      return nil
    }
    cache[i] = Sheet(cue: cue, image: image)
    return image
  }

  private func pigment(_ color: Color) -> V {
    let c = color.resolve(in: EnvironmentValues())
    return V(c.red, c.green, c.blue, 1)
  }
  // Render the current, deformed outlines into a smaller single-channel target.
  // Separate horizontal and vertical kernels keep the soft shadow independent
  // of glyph overlap and prevent clipping at the atlas edges.
  private func projectLight(
    _ gpu: Pipeline, command: MTLCommandBuffer, image: PrintedPhrase, uniforms: inout Uniforms
  ) -> MTLTexture? {
    let scale = min(0.6, 325 / max(1, min(drawableSize.width, drawableSize.height)))
    let w = max(1, Int(drawableSize.width * scale))
    let h = max(1, Int(drawableSize.height * scale))
    if silhouette?.width != w || silhouette?.height != h || diffuse == nil {
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
      desc.storageMode = .private
      desc.usage = [.renderTarget, .shaderRead]
      silhouette = gpu.device.makeTexture(descriptor: desc)
      diffuse = gpu.device.makeTexture(descriptor: desc)
    }
    guard let silhouette, let diffuse else { return nil }
    func target(_ texture: MTLTexture) -> MTLRenderCommandEncoder? {
      let pass = MTLRenderPassDescriptor()
      let surface = pass.colorAttachments[0]!
      surface.texture = texture
      surface.loadAction = .clear
      surface.clearColor = MTLClearColorMake(0, 0, 0, 0)
      surface.storeAction = .store
      return command.makeRenderCommandEncoder(descriptor: pass)
    }
    guard let mask = target(silhouette) else { return nil }
    mask.label = "Moving silhouette"
    mask.setRenderPipelineState(gpu.veil)
    mask.setVertexBuffer(image.letters, offset: 0, index: 0)
    mask.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
    mask.setFragmentTexture(image.atlas, index: 0)
    mask.drawPrimitives(
      type: .triangle, vertexStart: 0, vertexCount: 72, instanceCount: image.count)
    mask.endEncoding()
    guard let blur = target(diffuse) else { return nil }
    blur.label = "Light diffusion"
    blur.setRenderPipelineState(gpu.soften)
    blur.setFragmentTexture(silhouette, index: 0)
    blur.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    blur.endEncoding()
    // Gallery completes the vertical pass in lampFragment. World needs a
    // true two-dimensional light field before any surface can sample it.
    if state?.mode == .world, let vertical = target(silhouette) {
      vertical.label = "World • diffuse light"
      vertical.setRenderPipelineState(gpu.vertical)
      vertical.setFragmentTexture(diffuse, index: 0)
      vertical.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      vertical.endEncoding()
      return silhouette
    }
    return diffuse
  }

  #if !os(tvOS)
    // Reuse this view's pipeline and glyph cache on an IOSurface, with no
    // window, screen capture, second display link or access to player chrome.
    private var filmPass: MTLRenderPassDescriptor?
    private var filmed = false

    func render(_ sample: KineticType, into texture: MTLTexture) -> Bool {
      guard sample.mode != .world || Self.engine?.environment != nil else { return false }
      let size = CGSize(width: texture.width, height: texture.height)
      if bounds.size != size {
        autoResizeDrawable = false
        #if os(macOS)
          setFrameSize(size)
        #else
          frame = CGRect(origin: .zero, size: size)
        #endif
        drawableSize = size
      }
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = texture
      pass.colorAttachments[0].loadAction = sample.mode == .world ? .clear : .load
      pass.colorAttachments[0].storeAction = .store
      filmPass = pass
      state = sample
      filmed = false
      defer {
        filmPass = nil
        state = nil
      }
      draw(bounds)
      return filmed
    }
  #endif

  override func draw(_ rect: CGRect) {
    guard let s = state, bounds.width > 1, bounds.height > 1 else { return }
    guard let gpu = Self.engine else {
      fail(s)
      return
    }
    #if os(tvOS)
      // A queued triple-buffered 4K frame can leave the main thread waiting on
      // nextDrawable. Skip work rather than block playback, and sample the latest clock.
      guard pending.wait(timeout: .now()) == .success else {
        budget.missed()
        return
      }
      var submitted = false
      defer { if !submitted { pending.signal() } }
    #endif
    let key = Stamp(
      seed: s.style.seed, edition: s.style.edition.rawValue, world: s.world.rawValue,
      score: s.score.seed,
      interpretation: s.style.analysis?.identity,
      wide: Int(bounds.width.rounded()), high: Int(bounds.height.rounded()), mode: s.mode,
      controls: s.controls, large: s.large)
    if stamp != key {
      reported = false
      cache.removeAll(keepingCapacity: true)
      unsupported.removeAll(keepingCapacity: true)
      stamp = key
    }
    let cues = s.score.cues
    var current: PrintedPhrase?
    var bridge: [V]?
    var fold = V.zero
    var origin: PrintedPhrase?
    var destination: PrintedPhrase?
    var travel: Double = -1
    var base = 0
    if let i = s.active, cues.indices.contains(i) {
      base = i
      current = phrase(i, s, gpu)
      if current == nil { fail(s) } else { reported = false }
    } else {
      var lo = 0
      var hi = cues.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if cues[mid].start <= s.time { lo = mid + 1 } else { hi = mid }
      }
      base = lo
    }
    if cache.count > 4 { cache = cache.filter { abs($0.key - base) <= 1 } }
    if !s.settled && (s.active != nil || s.score.indices(at: s.time).isEmpty) {
      for j in [base - 1, base] where j >= 0 && j + 1 < cues.count {
        let join = s.score.passages.joins[j + 1]
        if join != .cut && join != .ink,
          let phase = Choreography.lightTransfer(from: cues[j], to: cues[j + 1], at: s.time),
          let from = phrase(j, s, gpu), let to = phrase(j + 1, s, gpu),
          !from.plan.rapid && !to.plan.rapid
        {
          let start = from.anchors
          let end = to.anchors
          let strength: Float = s.score.journey.accents[j + 1] == .plain ? 0.57 : 1
          // Both sets of letters meet on the same contour. The hinge stays
          // illuminated through a tiny breath without keeping old text onscreen.
          let edge = min(0, s.time - cues[j].end) + max(0, s.time - cues[j + 1].start)
          let pivot = (V(start.z, start.w, 0, 0) + V(end.x, end.y, 0, 0)) * 0.5
          fold = V(pivot.x, pivot.y, Float(edge) / 1e6, Float(join.rawValue))
          bridge = [
            V(start.z, start.w, end.x, end.y),
            V(Float(phase), Float(join.rawValue), strength, Float(s.style.edition.rawValue)),
          ]
          break
        }
        if join == .ink,
          let phase = Choreography.transfer(from: cues[j], to: cues[j + 1], at: s.time)
        {
          origin = phrase(j, s, gpu)
          destination = phrase(j + 1, s, gpu)
          travel = phase
          break
        }
      }
    }
    #if !os(tvOS)
      guard let pass = filmPass ?? currentRenderPassDescriptor else { return }
      let drawable = filmPass == nil ? currentDrawable : nil
      guard filmPass != nil || drawable != nil else { return }
    #else
      guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
    #endif
    guard let command = gpu.queue.makeCommandBuffer() else { return }
    command.label = "Aksara • type"
    let unit = min(bounds.width, bounds.height)
    let viewport = V(
      Float(bounds.width / unit), Float(bounds.height / unit),
      Float(min(drawableSize.width, drawableSize.height)), Float(s.mode.intensity))
    let arc = s.score.journey.frame(at: s.time)
    let time = s.still ? 0 : Float(s.time) / 1e6
    let motion = Float((s.style.seed % 137) + 7)
    var u = Uniforms(
      screen: viewport, timing: .zero, behavior: .zero, paint: pigment(s.colors.pearl),
      accent: pigment(s.colors.glint), light: pigment(s.colors.ice),
      camera: V(time, Float(arc.light), Float(travel), motion), rhythm: .zero, focus: .zero,
      joins: .zero, fold: fold)
    if s.colors.daylight { u.paint.w = 0 }
    let inWorld = s.mode == .world && gpu.environment != nil
    if inWorld {
      u.joins.w = Float(4096 * (s.world.rawValue + 1))
      u.paint = V(1, 0.96, 0.88, 1)
      let highlights: [V] = [
        V(0.48, 0.95, 1, 1), V(1, 0.88, 0.46, 1), V(1, 0.76, 0.44, 1), V(0.59, 0.87, 1, 1),
        V(1, 0.57, 0.85, 1), V(1, 0.49, 0.23, 1), V(1, 0.36, 0.18, 1),
      ]
      // Carry the Gallery's key light into signs, water and atmospheric scatter.
      let key = pigment(s.colors.flame)
      u.accent =
        0.22 * highlights[[2, 0, 1, 4, 3, 5, 3, 0, 1, 2, 4][s.world.group]] + 0.58 * key + 0.20
        * u.accent
      if s.colors.daylight { u.light = 0.55 * u.light + 0.45 * u.paint }
    }
    var shadow: MTLTexture?
    if let current, let index = s.active {
      let cue = cues[index]
      u.focus = current.focus
      let marks = s.score.passages.joins
      let attachedIn =
        index > 0 && cue.start - cues[index - 1].end <= 120_000
        && cues[index - 1].end <= cue.start
      let attachedOut =
        index + 1 < cues.count && cues[index + 1].start - cue.end <= 120_000
        && cues[index + 1].start >= cue.end
      let material = inWorld ? 0 : s.style.edition.rawValue + 1
      let nextReturn = index + 1 < cues.count && s.score.journey.accents[index + 1] == .returnPhrase
      let flags =
        (attachedIn ? 1 : 0) + (attachedOut ? 2 : 0)
        + (s.style.edition == .fan && !inWorld ? 4 : 0)
        + (current.plan.han ? 8 : 0) + 16 * material + (nextReturn ? 1024 : 0)
        + (current.stacked ? 2048 : 0)
        + (inWorld ? 4096 * (s.world.rawValue + 1) : 0)
      let accent = s.score.journey.accents[index]
      u.joins = V(
        Float(marks[index].rawValue), Float(marks[index + 1].rawValue), index % 2 == 0 ? 1 : -1,
        Float(flags))
      let plan = current.plan
      let elapsed = s.settled ? plan.duration * 0.48 : Double(s.time - cue.start) / 1e6
      let pulse = s.settled ? 0 : s.score.pulse.strength(at: s.time, in: cue)
      u.rhythm = V(Float(pulse), Float(plan.variation % 31), s.settled ? 1 : 0, Float(s.style.pace))
      let arrive = plan.enter
      let leave = plan.release
      u.timing = V(Float(elapsed), Float(plan.duration), Float(arrive), Float(leave))
      u.behavior = V(
        Float(plan.gesture.rawValue), Float(plan.response), plan.rapid ? 1 : 0,
        max(Float(accent.rawValue - 2), plan.hook ? (cue.occurrence > 1 ? 2 : 1) : 0))
      if let reading = s.style.analysis, reading.feeling.indices.contains(index) {
        let previous = reading.feeling[max(0, index - 1)]
        let warmth = previous + (reading.feeling[index] - previous) * min(1, elapsed / 0.65)
        let tonal = warmth > 0 ? V(1, 0.58, 0.18, 1) : V(0.16, 0.45, 0.98, 1)
        let tint = Float(abs(warmth)) * 0.53
        u.light = (1 - tint) * u.light + tint * tonal
        if !s.colors.daylight { u.accent = (1 - tint) * u.accent + tint * tonal }
      }
      // A little pigment is always present at the emphasis, including with a neutral sleeve.
      if !s.colors.daylight && s.mode != .midnight && !inWorld {
        let tint = pigment(s.colors.flame)
        u.accent = 0.54 * u.accent + 0.31 * tint + 0.15 * u.paint
      }
      if s.mode == .midnight {
        // Scale the radiance of the type with actual coverage. Only the
        // pigment changes. The type size stays comfortable across the room.
        let level = 0.932 - min(0.24, current.coverage * 3.15)
        let dim = V(level, level, level, 1)
        u.paint *= dim
        u.accent *= dim
        u.light *= dim
      }
      shadow = projectLight(gpu, command: command, image: current, uniforms: &u)
    }
    // In World the entire performance, including dissolving strokes, is a light
    // source. The environment samples it at the wall, the mirror ray and the ground.
    var output = pass
    if inWorld {
      guard let surface = pass.colorAttachments[0].texture else { return }
      let w = surface.width
      let h = surface.height
      if projection?.width != w || projection?.height != h {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.renderTarget, .shaderRead]
        projection = gpu.device.makeTexture(descriptor: desc)
      }
      if let projection {
        output = MTLRenderPassDescriptor()
        let surface = output.colorAttachments[0]!
        surface.texture = projection
        surface.loadAction = .clear
        surface.storeAction = .store
        surface.clearColor = MTLClearColorMake(0, 0, 0, 0)
      }
    } else {
      projection = nil
      #if os(tvOS)
        plates = nil
      #endif
    }
    guard let encoder = command.makeRenderCommandEncoder(descriptor: output) else { return }
    if let bridge {
      encoder.setRenderPipelineState(gpu.connectingLight)
      encoder.setVertexBytes(bridge, length: 2 * MemoryLayout<V>.stride, index: 0)
      encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
      encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 130)
    }
    if let current {
      if !current.plan.rapid && !s.settled {
        encoder.setRenderPipelineState(gpu.threads)
        encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(
          type: .lineStrip, vertexStart: 0, vertexCount: 196, instanceCount: 52)
      }
      if let shadow, !inWorld {
        encoder.setRenderPipelineState(gpu.light)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(shadow, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      }
      if !current.plan.rapid && !s.settled && (u.joins.y == 7 || current.plan.gesture == .falling) {
        encoder.setRenderPipelineState(gpu.wisps)
        encoder.setVertexBuffer(current.dust, offset: 0, index: 0)
        encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: PrintedPhrase.points)
      }
      encoder.setRenderPipelineState(gpu.ink)
      encoder.setVertexBuffer(current.letters, offset: 0, index: 0)
      encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
      encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
      encoder.setFragmentTexture(current.atlas, index: 0)
      encoder.drawPrimitives(
        type: .triangle, vertexStart: 0, vertexCount: 6 * 6 * 2, instanceCount: current.count)
    }
    if let from = origin, let to = destination {
      u.behavior.x = Float(to.plan.gesture.rawValue)
      u.behavior.y = Float(to.plan.response)
      encoder.setRenderPipelineState(gpu.cloud)
      encoder.setVertexBuffer(from.dust, offset: 0, index: 0)
      encoder.setVertexBuffer(to.dust, offset: 0, index: 1)
      encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2)
      encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: PrintedPhrase.points)
    }
    encoder.endEncoding()
    if inWorld, let projection, let standard = gpu.environment {
      var surface = pass
      var pipeline = standard
      #if os(tvOS)
        budget.select(s.world.rawValue)
        let height = min(projection.height, budget.height)
        let width = max(1, projection.width * height / projection.height)
        var layers: Plates?
        if height < projection.height, let scenery = gpu.scenery, gpu.finish != nil {
          if plates?.scene.width != width || plates?.scene.height != height {
            plates = Plates(gpu.device, width, height)
          }
          if let plates {
            layers = plates
            surface = plates.renderPass()
            pipeline = scenery
          }
        }
      #endif
      guard let environment = command.makeRenderCommandEncoder(descriptor: surface) else { return }
      environment.label = "World • " + s.world.name
      // An accent can open the dome, change the sky or tilt a fan. Keep
      // those reactions continuous and tied to cue time, even after scrubbing.
      var chapter: Float = 1
      if let i = s.active, !s.still {
        let cue = cues[i]
        let near = min(s.time - cue.start, cue.end - s.time)
        let x = max(0, min(1, Float(near) / 460_000))
        chapter += (Float(s.score.journey.accents[i].rawValue) - 1) * x * x * (3 - 2 * x)
      }
      var roomViewport = viewport
      #if os(tvOS)
        if let layers { roomViewport.z = Float(min(layers.scene.width, layers.scene.height)) }
      #endif
      let world = [
        roomViewport, V(time, Float(s.world.rawValue), motion, Float(s.still ? 0 : arc.light)),
        u.accent, u.light,
        V(u.rhythm.x, shadow == nil ? 0 : 1, s.controls ? 1 : 0, chapter),
      ]
      environment.setRenderPipelineState(pipeline)
      environment.setFragmentTexture(projection, index: 0)
      environment.setFragmentTexture(shadow ?? projection, index: 1)
      environment.setFragmentBytes(world, length: 5 * MemoryLayout<V>.stride, index: 0)
      environment.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      environment.endEncoding()
      #if os(tvOS)
        if let layers, let finish = gpu.finish {
          pass.colorAttachments[0].loadAction = .dontCare
          guard let final = command.makeRenderCommandEncoder(descriptor: pass) else { return }
          final.label = "Native-resolution lettering"
          final.setRenderPipelineState(finish)
          final.setFragmentTexture(projection, index: 0)
          final.setFragmentTexture(layers.scene, index: 1)
          final.setFragmentTexture(layers.ink, index: 2)
          final.setFragmentTexture(layers.uv, index: 3)
          final.setFragmentBytes(world, length: 5 * MemoryLayout<V>.stride, index: 0)
          final.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
          final.endEncoding()
        }
      #endif
    }
    #if os(tvOS)
      let gate = pending
      let frameID = s.world.rawValue
      let measuredHeight = budget.height
      command.addCompletedHandler { [weak self] buffer in
        gate.signal()
        if inWorld {
          let interval = (buffer.gpuEndTime - buffer.gpuStartTime) * 1_000
          Task { @MainActor in
            self?.budget.record(milliseconds: interval, scene: frameID, height: measuredHeight)
          }
        }
      }
      submitted = true
    #endif
    #if !os(tvOS)
      if let drawable {
        command.present(drawable)
      } else {
        command.commit()
        // The encoder must not consume the pixel buffer until rendering finishes.
        command.waitUntilCompleted()
        filmed = command.status == .completed && (s.active == nil || current != nil)
        return
      }
    #elseif os(tvOS) && !targetEnvironment(simulator)
      // SwiftUI and the ink layer finish at different times. Keep consecutive
      // drawable presentations at least two display ticks apart on a 60 Hz TV.
      command.present(drawable, afterMinimumDuration: 1.0 / 30.0)
    #else
      command.present(drawable)
    #endif
    command.commit()
    // Warm the following atlas after presentation, well before the boundary.
    // Skip busy frames, short attacks and background playback.
    if let i = s.active, i + 1 < cues.count, cache[i + 1] == nil, unsupported[i + 1] == nil,
      s.time - cues[i].start > 270_000, cues[i].end - s.time > 300_000,
      !s.settled && !s.still, Choreography.eligible(cues[i + 1])
    {
      _ = phrase(i + 1, s, gpu)
    }
  }
}
