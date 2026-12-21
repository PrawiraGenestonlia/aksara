import Foundation

@main struct DisplayProof {
  @MainActor static func main() async throws {
    let display = PlaybackDisplay()
    for expected in [true, true, false, false] {
      display.update(expected)
      try await Task.sleep(for: .milliseconds(250))
      let check = Process()
      let pipe = Pipe()
      check.executableURL = URL(filePath: "/usr/bin/pmset")
      check.arguments = ["-g", "assertions"]
      check.standardOutput = pipe
      try check.run()
      let lines = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .split(separator: "\n").filter {
          $0.contains("pid \(ProcessInfo.processInfo.processIdentifier)(")
        }
      check.waitUntilExit()
      guard check.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
      let held = lines.contains {
        $0.contains("PreventUserIdleDisplaySleep") || $0.contains("NoDisplaySleepAssertion")
      }
      print("Expected awake \(expected), display assertion \(held)")
      if expected != held {
        for line in lines { print(line) }
        throw CocoaError(.featureUnsupported)
      }
    }
  }
}
