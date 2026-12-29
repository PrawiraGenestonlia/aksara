#if os(macOS)
  import AksaraKit
  import AppKit
  import CoreServices

  /// Read only the current item and clock from an already-running Spotify
  /// process. The event vocabulary comes from Spotify.sdef. No script text,
  /// UI automation, private media APIs, playback commands or audio input.
  public actor DesktopSpotify {
    public enum Failure: Error { case notRunning, denied, unavailable }
    private static let bundleID = "com.spotify.client"
    private var approved: pid_t?
    private var cached: Recording?
    public init() {}

    static func code(_ name: String) -> UInt32 {
      precondition(name.utf8.count == 4)
      return name.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private typealias Descriptor = NSAppleEventDescriptor

    static func query(
      _ name: String, track: Bool, pid: pid_t
    ) throws -> NSAppleEventDescriptor {
      func property(_ key: String, of container: Descriptor) throws -> Descriptor {
        let spec = Descriptor.record()
        spec.setDescriptor(Descriptor(typeCode: code("prop")), forKeyword: code("want"))
        spec.setDescriptor(Descriptor(enumCode: code("prop")), forKeyword: code("form"))
        spec.setDescriptor(Descriptor(typeCode: code(key)), forKeyword: code("seld"))
        spec.setDescriptor(container, forKeyword: code("from"))
        guard let object = spec.coerce(toDescriptorType: code("obj ")) else {
          throw Failure.unavailable
        }
        return object
      }
      let event = Descriptor(
        eventClass: code("core"), eventID: code("getd"),
        targetDescriptor: Descriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
      let container = try track ? property("pTrk", of: .null()) : .null()
      event.setParam(try property(name, of: container), forKeyword: code("----"))
      return event
    }

    private func get(_ name: String, track: Bool = false, pid: pid_t) throws -> Descriptor {
      try Task.checkCancellation()
      let event = try Self.query(name, track: track, pid: pid)
      let reply: Descriptor
      do {
        reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.7)
      } catch {
        if (error as NSError).code == -1743 { throw Failure.denied }
        throw Failure.unavailable
      }
      let code = reply.paramDescriptor(forKeyword: Self.code("errn"))?.int32Value ?? 0
      if code == -1743 { throw Failure.denied }
      guard code == 0, let result = reply.paramDescriptor(forKeyword: Self.code("----")),
        result.descriptorType != Self.code("null"), result.descriptorType != Self.code("msng")
      else { throw Failure.unavailable }
      return result
    }

    /// Normalize the URI and web forms without opening the link. Only
    /// ordinary music tracks have a usable identity for lyric lookups.
    static func trackURI(_ value: String?) -> String? {
      guard let value else { return nil }
      let prefix = "spotify:track:"
      let key: String
      if value.hasPrefix(prefix) {
        key = String(value.dropFirst(prefix.count))
      } else if let url = URL(string: value), url.scheme == "https",
        url.host == "open.spotify.com", url.pathComponents.count == 3,
        url.pathComponents[1] == "track"
      {
        key = url.lastPathComponent
      } else {
        return nil
      }
      guard (1...64).contains(key.utf8.count),
        key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
      else { return nil }
      return prefix + key
    }

    /// A few clients return seconds as declared in Spotify.sdef, while the
    /// desktop app commonly reports the duration in milliseconds.
    static func recording(id: String, name: String, artist: String, album: String, duration: Int)
      -> Recording?
    {
      guard let id = trackURI(id),
        !Recording.key(name).isEmpty, !Recording.key(artist).isEmpty,
        (1...3_600_000).contains(duration)
      else { return nil }
      return Recording(
        id: String(id.dropFirst("spotify:track:".count)), title: name, artist: artist, album: album,
        duration: Micros(duration) * (duration <= 3600 ? 1_000_000 : 1_000))
    }

    public func read(previous: PlayingTrack?) async throws -> PlayingTrack? {
      let process = await MainActor.run {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
          .first(where: { !$0.isTerminated })?.processIdentifier
      }
      try Task.checkCancellation()
      guard let pid = process, pid > 0 else {
        approved = nil
        cached = nil
        throw Failure.notRunning
      }
      if approved != pid {
        let target = Descriptor(processIdentifier: pid)
        let permission = AEDeterminePermissionToAutomateTarget(
          target.aeDesc, Self.code("core"), Self.code("getd"), true)
        if permission == -1743 { throw Failure.denied }
        guard permission == noErr else { throw Failure.unavailable }
        approved = pid
        cached = nil
      }
      return try Self.snapshot(previous: previous, cached: &cached) { key, track in
        try get(key, track: track, pid: pid)
      }
    }

    static func snapshot(
      previous: PlayingTrack?, cached: inout Recording?,
      read: (_ key: String, _ track: Bool) throws -> NSAppleEventDescriptor
    ) throws -> PlayingTrack? {
      let state = try read("pPlS", false).enumCodeValue
      guard state == Self.code("kPSP") || state == Self.code("kPSp") else { return nil }
      guard let id = try trackURI(read("spur", true).stringValue) else { return nil }
      if cached.map({ "spotify:track:" + $0.id }) != id {
        cached = try Self.recording(
          id: id, name: read("pnam", true).stringValue ?? "",
          artist: read("pArt", true).stringValue ?? "",
          album: read("pAlb", true).stringValue ?? "",
          duration: Int(read("pDur", true).int32Value))
      }
      guard let song = cached else { return nil }
      let start = ProcessInfo.processInfo.systemUptime
      let seconds = try read("pPos", false).doubleValue
      let end = ProcessInfo.processInfo.systemUptime
      // A skip must never combine one track's text with another one's clock.
      guard try trackURI(read("spur", true).stringValue) == id else {
        cached = nil
        return nil
      }
      return PlayingTrack(
        desktopSong: song, playing: state == Self.code("kPSP"), seconds: seconds,
        sampled: Micros((start + end) * 500_000), previous: previous)
    }
  }
#endif
