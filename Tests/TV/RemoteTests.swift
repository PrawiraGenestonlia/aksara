import XCTest

@MainActor
final class RemoteTests: XCTestCase {
  private let remote = XCUIRemote.shared
  private func capture(_ title: String) {
    let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    screen.name = title
    screen.lifetime = .keepAlways
    add(screen)
  }

  private func move(_ app: XCUIApplication, to name: String, dir: XCUIRemote.Button) {
    let target = app.buttons[name]
    XCTAssertTrue(target.waitForExistence(timeout: 6), app.debugDescription)
    for _ in 0..<7 where !target.hasFocus { remote.press(dir) }
    XCTAssertTrue(target.wait(for: \.hasFocus, toEqual: true, timeout: 2), app.debugDescription)
  }

  #if AKSARA_APPLE_MUSIC
    func testAppleMusicRemote() async throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--welcome", "--initial-gallery", "--controls"]
      app.launch()
      move(app, to: "choose-apple-music", dir: .down)
      capture("SourceTV")
      remote.press(.select)
      XCTAssertTrue(
        app.buttons["Homeward Mix, Juniper"].waitForExistence(timeout: 7), app.debugDescription)
      XCTAssertFalse(app.buttons["Choose speaker"].exists)
      move(app, to: "Playlists", dir: .left)
      remote.press(.right)
      remote.press(.select)
      XCTAssertTrue(app.buttons["Homeward, Juniper"].waitForExistence(timeout: 5))
      remote.press(.down)
      move(app, to: "Homeward, Juniper", dir: .left)
      capture("MusicShelfTV")
      remote.press(.select)
      XCTAssertTrue(app.buttons["Play album"].wait(for: \.hasFocus, toEqual: true, timeout: 5))
      remote.press(.select)
      XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 6), app.debugDescription)
      XCTAssertTrue(app.buttons["Lyrics"].exists)
      let ink = app.descendants(matching: .any)["kinetic-ink"].firstMatch
      XCTAssertTrue(
        ink.wait(for: \.label, toEqual: "A ripple on the water", timeout: 5), app.debugDescription)
      try await Task.sleep(for: .seconds(1))
      capture("AppleGalleryTV")
      remote.press(.playPause)
      XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
      move(app, to: "View · Gallery", dir: .left)
      for view in ["World", "Midnight", "Gallery"] {
        remote.press(.select)
        XCTAssertTrue(
          app.buttons["View · " + view].wait(for: \.hasFocus, toEqual: true, timeout: 4))
        XCTAssertEqual(ink.label, "A ripple on the water")
        capture("Apple" + view)
      }
      remote.press(.right)
      XCTAssertTrue(app.buttons["Lyrics"].hasFocus)
      remote.press(.select)
      XCTAssertTrue(app.buttons["Sing along"].wait(for: \.hasFocus, toEqual: true, timeout: 5))
      XCTAssertTrue(app.buttons["Earlier"].exists)
      remote.press(.menu)
      remote.press(.playPause)
      XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
      move(app, to: "Next", dir: .right)
      remote.press(.select)
      XCTAssertTrue(
        app.buttons.matching(NSPredicate(format: "value == %@", "Quiet Crossing, Quiet Houses"))
          .firstMatch.waitForExistence(timeout: 5))
      XCTAssertTrue(
        ink.wait(for: \.label, toEqual: "The ferry turns to silver", timeout: 5),
        app.debugDescription)
      remote.press(.menu)
      XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 4))
    }

    func testAppleMusicJoinsPlayingTrack() {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = [
        "--proof", "--apple-proof", "--apple-playing", "--idle-audit", "--initial-gallery",
        "-keepControls", "NO",
      ]
      app.launch()
      let stage = app.descendants(matching: .any)["kinetic-ink"].firstMatch
      XCTAssertTrue(stage.waitForExistence(timeout: 10), app.debugDescription)
      XCTAssertTrue(app.buttons["Hide controls"].waitForNonExistence(timeout: 3))
      XCTAssertTrue(
        app.descendants(matching: .any)["Idle disabled"].firstMatch.waitForExistence(timeout: 5))
      capture("AppleFocusTV")
      remote.press(.select)
      XCTAssertTrue(app.buttons["Lyrics"].waitForExistence(timeout: 5))
    }
  #else
    func testAppleMusicDisabled() {
      let app = XCUIApplication()
      app.launchArguments = [
        "--proof", "--welcome", "--apple-proof", "-musicSource", "Apple Music",
      ]
      app.launch()
      XCTAssertTrue(app.buttons["Connect Spotify"].waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["choose-apple-music"].exists)
    }
  #endif

  func testFirstListen() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--welcome", "--idle-audit"]
    app.launch()
    move(app, to: "Enter exhibition", dir: .down)
    capture("Welcome")
    remote.press(.select)
    XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), app.debugDescription)
    let stage = app.descendants(matching: .any)["kinetic-ink"].firstMatch
    XCTAssertTrue(stage.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.descendants(matching: .any)["Idle disabled"].firstMatch.waitForExistence(timeout: 5))
    try await Task.sleep(for: .seconds(1))
    capture("PreviewWorld")
    remote.press(.playPause)
    XCTAssertTrue(app.buttons["Resume exhibition"].waitForExistence(timeout: 5), app.debugDescription)
    move(app, to: "View · World", dir: .down)
    remote.press(.select)
    XCTAssertTrue(app.buttons["View · Midnight"].waitForExistence(timeout: 5))
    capture("PreviewMidnight")
    remote.press(.select)
    XCTAssertTrue(app.buttons["View · Gallery"].waitForExistence(timeout: 5))
    capture("PreviewGallery")
    move(app, to: "Next artwork", dir: .right)
    remote.press(.select)
    XCTAssertTrue(stage.wait(for: \.label, toEqual: "The sea keeps time", timeout: 5))
    move(app, to: "Hide controls", dir: .right)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 3))
    remote.press(.select)
    XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
    remote.press(.menu)
    XCTAssertTrue(app.buttons["Connect Spotify"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.descendants(matching: .any)["Idle restored"].firstMatch.waitForExistence(timeout: 5))
  }

  func testImmersiveRoundTrip() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--initial-gallery"]
    app.launch()
    let expand = app.buttons["Hide controls"]
    let clean = app.descendants(matching: .any)["kinetic-ink"].firstMatch
    XCTAssertTrue(clean.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(expand.exists)
    XCTAssertEqual(app.buttons.count, 0)
    capture("OpensOnArt")
    remote.press(.select)
    XCTAssertTrue(expand.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Playing on Kitchen speaker"].exists, app.debugDescription)
    XCTAssertFalse(app.staticTexts["Aksara"].exists)
    XCTAssertTrue(
      app.descendants(matching: .any)["kinetic-ink"].waitForExistence(timeout: 4),
      app.debugDescription)
    let layer = app.descendants(matching: .any)["kinetic-ink"].firstMatch
    let analysis = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", "MiniLM"), object: layer)
    XCTAssertEqual(XCTWaiter.wait(for: [analysis], timeout: 12), .completed, app.debugDescription)
    capture("Player")
    for _ in 0..<6 where !expand.hasFocus { remote.press(.right) }
    XCTAssertTrue(expand.hasFocus, app.debugDescription)
    capture("Expand")
    remote.press(.select)
    XCTAssertTrue(expand.waitForNonExistence(timeout: 3))
    XCTAssertEqual(app.buttons.count, 0)
    XCTAssertFalse(app.staticTexts["Playing on Kitchen speaker"].exists)
    capture("Performance")
    remote.press(.select)
    XCTAssertTrue(expand.waitForExistence(timeout: 4))
    XCTAssertTrue(expand.hasFocus)
    remote.press(.select)
    XCTAssertTrue(expand.waitForNonExistence(timeout: 3))
    remote.press(.menu)
    XCTAssertTrue(expand.waitForExistence(timeout: 4))
    capture("Restored")
  }

  func testBreakKeepsStage() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "--proof", "--controls", "--rest", "--initial-gallery", "-studySecond", "3",
    ]
    app.launch()
    let platter = app.descendants(matching: .any)["turntable"].firstMatch
    move(app, to: "View · Gallery", dir: .left)
    XCTAssertFalse(platter.exists)
    remote.press(.select)
    XCTAssertTrue(app.buttons["View · World"].waitForExistence(timeout: 5))
    XCTAssertFalse(platter.waitForExistence(timeout: 3))
    capture("LongRest")
    let returned = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'single light'")
    ).firstMatch
    XCTAssertTrue(returned.waitForExistence(timeout: 12), app.debugDescription)
    capture("VocalReturn")
    XCTAssertFalse(platter.exists)
  }

  func testExtendedFullscreen() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--immersive", "--tour", "--idle-audit", "--handoff"]
    app.launch()
    XCTAssertTrue(
      app.descendants(matching: .any)["Idle disabled"].firstMatch.waitForExistence(timeout: 10),
      app.debugDescription)
    for _ in 0..<5 {
      try await Task.sleep(for: .seconds(25))
      XCTAssertEqual(app.state, .runningForeground)
      XCTAssertTrue(app.descendants(matching: .any)["Idle disabled"].firstMatch.exists)
      XCTAssertEqual(app.buttons.count, 0)
      XCTAssertFalse(app.staticTexts["Playing on Terrace"].exists)
    }
    capture("Awake")
    remote.press(.menu)
    XCTAssertTrue(
      app.descendants(matching: .any)["Idle restored"].firstMatch.waitForExistence(timeout: 5),
      app.debugDescription)
  }

  func testHandoffDuringPerformance() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--immersive", "--handoff"]
    app.launch()
    XCTAssertTrue(
      app.descendants(matching: .any)["kinetic-ink"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.staticTexts["Playing on Kitchen speaker"].exists)
    let newOutput = app.staticTexts["Playing on Terrace"]
    XCTAssertFalse(newOutput.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(app.buttons.count, 0)
    capture("Handoff")
    remote.press(.select)
    XCTAssertTrue(app.buttons["Hide controls"].waitForExistence(timeout: 4))
    XCTAssertTrue(newOutput.exists)
  }

  func testViewAndLyrics() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--tour", "--initial-gallery", "--controls"]
    app.launch()
    move(app, to: "View · Gallery", dir: .left)
    XCTAssertFalse(app.buttons["Karaoke"].exists)
    XCTAssertFalse(app.buttons["Use scene"].exists)
    for view in ["World", "Midnight", "Gallery"] {
      remote.press(.select)
      XCTAssertTrue(
        app.buttons["View · " + view].wait(for: \.hasFocus, toEqual: true, timeout: 3),
        app.debugDescription)
      capture(view)
    }
    remote.press(.right)
    XCTAssertTrue(app.buttons["Lyrics"].hasFocus)
    remote.press(.select)
    XCTAssertTrue(
      app.buttons["Sing along"].wait(for: \.hasFocus, toEqual: true, timeout: 4),
      app.debugDescription)
    capture("LyricTools")
    remote.press(.select)
    XCTAssertTrue(app.buttons["Lyrics"].wait(for: \.isSelected, toEqual: true, timeout: 3))
    capture("Lyrics")
    move(app, to: "Hide controls", dir: .right)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Hide controls"].waitForNonExistence(timeout: 4))
    capture("Sing")
    remote.press(.menu)
    move(app, to: "View · Gallery", dir: .left)
    remote.press(.select)
    XCTAssertFalse(app.buttons["Lyrics"].isSelected)
    XCTAssertTrue(app.buttons["View · Gallery"].exists)
  }
  func testTiming() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--tour", "--initial-gallery", "--controls"]
    app.launch()
    move(app, to: "Playback options", dir: .right)
    remote.press(.select)
    let done = app.buttons["Done"]
    XCTAssertTrue(done.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    capture("Options")
    XCTAssertFalse(app.buttons["Earlier"].exists)
    remote.press(.menu)
    move(app, to: "Lyrics", dir: .left)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Wrong lyrics?"].waitForExistence(timeout: 3), app.debugDescription)
    XCTAssertFalse(app.buttons["Shuffle"].exists)
    remote.press(.up)
    move(app, to: "Reset", dir: .right)
    remote.press(.select)
    remote.press(.left)
    XCTAssertTrue(app.buttons["Later"].hasFocus, app.debugDescription)
    remote.press(.select)
    let adjust = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '0.1 s later'"))
      .firstMatch
    XCTAssertTrue(adjust.waitForExistence(timeout: 3), app.debugDescription)
    capture("Timing")
    remote.press(.right)
    remote.press(.select)
    XCTAssertTrue(adjust.waitForNonExistence(timeout: 3))
    remote.press(.menu)
    XCTAssertTrue(app.buttons["Lyrics"].wait(for: \.hasFocus, toEqual: true, timeout: 4))
  }
  func testIdleRecordStartsOnChosenSpeaker() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "--proof", "--preview-library", "--idle", "--initial-gallery", "--intro", "--controls",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["Choose speaker"].waitForExistence(timeout: 8), app.debugDescription)
    move(app, to: "Playlists", dir: .left)
    capture("Idle")
    remote.press(.right)
    remote.press(.select)
    XCTAssertTrue(app.buttons["After Rain, Still Water"].waitForExistence(timeout: 4))
    remote.press(.down)
    move(app, to: "After Rain, Still Water", dir: .left)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Play album"].wait(for: \.hasFocus, toEqual: true, timeout: 4))
    remote.press(.select)
    move(app, to: "Kitchen speaker", dir: .up)
    capture("Speakers")
    remote.press(.down)
    move(app, to: "Terrace", dir: .down)
    remote.press(.select)
    XCTAssertTrue(
      app.staticTexts["Playing on Terrace"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(app.buttons["Record shelf"].exists)
    move(app, to: "Next", dir: .right)
    remote.press(.select)
    let current = app.buttons["Record shelf"]
    XCTAssertTrue(current.wait(for: \.exists, toEqual: true, timeout: 4))
    try await Task.sleep(for: .milliseconds(1150))
    XCTAssertTrue((current.value as? String)?.contains("Cerulean") == true, app.debugDescription)
    XCTAssertTrue(app.staticTexts["Playing on Terrace"].exists)
    capture("Next")
    move(app, to: "Previous", dir: .left)
    remote.press(.select)
    try await Task.sleep(for: .milliseconds(1300))
    XCTAssertTrue((current.value as? String)?.contains("After Rain") == true, app.debugDescription)
    capture("Previous")
  }

  func testAutomaticShelfPages() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--preview-library", "--idle", "--paged"]
    app.launch()
    XCTAssertTrue(app.buttons["Night drive, Still Water"].waitForExistence(timeout: 8))
    XCTAssertFalse(app.buttons["Load more"].exists)
    for _ in 0..<9 {
      remote.press(.down)
      try await Task.sleep(for: .milliseconds(270))
    }
    XCTAssertTrue(
      app.buttons["Daybreak Finale, Still Water"].waitForExistence(timeout: 5), app.debugDescription
    )
    capture("Scrolled")
  }

  func testDoubleSkipConfirmsLatest() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--controls", "--double-skip", "--initial-gallery"]
    app.launch()
    let heading = app.buttons["Record shelf"]
    XCTAssertTrue(heading.waitForExistence(timeout: 7), app.debugDescription)
    let reached = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", "North Shore"), object: heading)
    await fulfillment(of: [reached], timeout: 7)
    try await Task.sleep(for: .milliseconds(540))
    XCTAssertTrue((heading.value as? String)?.contains("North Shore") == true, app.debugDescription)
    capture("TwoSkips")
  }

  func testLibraryFocus() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--preview-library", "--intro", "--initial-gallery"]
    app.launch()
    XCTAssertTrue(
      app.buttons["Playlists"].wait(for: \.hasFocus, toEqual: true, timeout: 7),
      app.debugDescription)
    capture("Shelf")
    remote.press(.right)
    remote.press(.select)
    let first = app.buttons["After Rain, Still Water"]
    XCTAssertTrue(first.waitForExistence(timeout: 4), app.debugDescription)
    remote.press(.down)
    move(app, to: "After Rain, Still Water", dir: .left)
    capture("Lift")
    remote.press(.select)
    let play = app.buttons["Play album"]
    XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    capture("Detail")
    remote.press(.menu)
    XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    remote.press(.right)
    let single = app.buttons["Table for Two, Juniper"]
    XCTAssertTrue(single.hasFocus, app.debugDescription)
    remote.press(.select)
    XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    let one = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1 track'")).firstMatch
    XCTAssertTrue(one.waitForExistence(timeout: 4), app.debugDescription)
    capture("Single")
    remote.press(.menu)
    XCTAssertTrue(single.wait(for: \.hasFocus, toEqual: true, timeout: 4))
    remote.press(.left)
    XCTAssertTrue(first.hasFocus)
    remote.press(.select)
    XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    remote.press(.select)
    let platter = app.descendants(matching: .any)["turntable"].firstMatch
    XCTAssertTrue(platter.waitForExistence(timeout: 3), app.debugDescription)
    XCTAssertFalse(app.buttons["Hide controls"].exists)
    capture("Intro")
    XCTAssertTrue(platter.waitForNonExistence(timeout: 10))
    capture("FirstLine")
  }
}
