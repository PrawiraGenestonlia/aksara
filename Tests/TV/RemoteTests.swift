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
      XCTAssertTrue(app.buttons["Open Live Gallery"].waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["choose-apple-music"].exists)
    }
  #endif

  func testFirstListen() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--welcome", "--idle-audit"]
    app.launch()
    let awake = app.descendants(matching: .any)["Idle disabled"].firstMatch
    XCTAssertTrue(awake.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(awake.value as? String, "4 hours")
    move(app, to: "Enter exhibition", dir: .down)
    capture("Welcome")
    remote.press(.select)
    XCTAssertTrue(app.buttons["Write a line"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["Done"].exists)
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
    // Wait for each animated focus change before sending another right press.
    // A burst can run past Next before the accessibility snapshot catches up.
    for item in ["Previous artwork", "Resume exhibition", "Next artwork"] {
      remote.press(.right)
      XCTAssertTrue(app.buttons[item].wait(for: \.hasFocus, toEqual: true, timeout: 3), item)
    }
    remote.press(.select)
    XCTAssertTrue(stage.wait(for: \.label, toEqual: "The sea keeps time", timeout: 5))
    for item in ["Hide words", "Hide controls"] {
      remote.press(.right)
      XCTAssertTrue(app.buttons[item].wait(for: \.hasFocus, toEqual: true, timeout: 3), item)
    }
    remote.press(.select)
    XCTAssertTrue(app.buttons["Write a line"].waitForNonExistence(timeout: 3))
    remote.press(.select)
    XCTAssertTrue(app.buttons["Write a line"].waitForExistence(timeout: 5))
    remote.press(.menu)
    XCTAssertTrue(app.buttons["Open Live Gallery"].waitForExistence(timeout: 5))
    XCTAssertTrue(awake.waitForExistence(timeout: 5))
  }

  func testAwakeTimerAndRemoteRenewal() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "--proof", "--preview-library", "--idle", "--idle-audit", "--short-idle-test",
      "-tvAwakeHours", "4",
    ]
    app.launch()
    let awake = app.descendants(matching: .any)["Idle disabled"].firstMatch
    let restored = app.descendants(matching: .any)["Idle restored"].firstMatch
    XCTAssertTrue(awake.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(app.buttons["Choose speaker"].waitForExistence(timeout: 4))
    XCTAssertTrue(restored.waitForExistence(timeout: 12), app.debugDescription)
    XCTAssertEqual(app.state, .runningForeground)
    remote.press(.down)
    XCTAssertTrue(awake.waitForExistence(timeout: 4), app.debugDescription)
    XCTAssertTrue(restored.waitForExistence(timeout: 12))
    remote.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 6)
      || app.state == .runningBackgroundSuspended)
    app.activate()
    XCTAssertTrue(awake.waitForExistence(timeout: 5))
  }

  private func openWakePicker(_ app: XCUIApplication) {
    move(app, to: "More", dir: .up)
    remote.press(.select)
    XCTAssertFalse(app.buttons["Done"].exists)
    move(app, to: "Advanced Settings", dir: .down)
    remote.press(.select)
    let awake = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'Keep TV awake'")).firstMatch
    XCTAssertTrue(awake.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(app.buttons["Done"].exists)
    capture("SettingsTop")
    for _ in 0..<7 where !awake.hasFocus { remote.press(.down) }
    XCTAssertTrue(awake.hasFocus, app.debugDescription)
    capture("TVSettings")
    remote.press(.select)
    let unlimited = app.descendants(matching: .any)["While open"].firstMatch
    XCTAssertTrue(unlimited.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["Done"].exists)
    capture("AwakeOptions")
  }

  func testBackFromSettings() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--controls", "--initial-gallery"]
    app.launch()
    openWakePicker(app)
    let unlimited = app.descendants(matching: .any)["While open"].firstMatch
    let awake = app.cells["Keep TV awake"]
    remote.press(.menu)
    XCTAssertTrue(unlimited.waitForNonExistence(timeout: 4))
    XCTAssertTrue(awake.waitForExistence(timeout: 4))
    remote.press(.menu)
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(awake.exists)
  }

  func testBackFromPlaybackDevices() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--controls", "--initial-gallery", "--preview-library"]
    app.launch()
    move(app, to: "Live Gallery", dir: .right)
    remote.press(.select)
    move(app, to: "More", dir: .up)
    remote.press(.select)
    move(app, to: "Playing on", dir: .down)
    remote.press(.select)
    let refresh = app.descendants(matching: .any)["Refresh devices"].firstMatch
    XCTAssertTrue(refresh.waitForExistence(timeout: 7), app.debugDescription)
    XCTAssertFalse(app.buttons["Done"].exists)
    capture("PlaybackDevices")
    remote.press(.down)
    capture("SpeakerFocus")
    for _ in 0..<4 where !refresh.hasFocus { remote.press(.down) }
    XCTAssertTrue(refresh.hasFocus)
    capture("RefreshFocus")
    remote.press(.menu)
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(refresh.exists)
  }

  func testBackFromOtherVersions() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--controls", "--initial-gallery"]
    app.launch()
    move(app, to: "More", dir: .up)
    remote.press(.select)
    move(app, to: "Lyrics", dir: .down)
    remote.press(.left)
    move(app, to: "Choose another recording…", dir: .down)
    remote.press(.select)
    XCTAssertTrue(app.staticTexts["Other versions"].waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(app.buttons["Done"].exists)
    remote.press(.menu)
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.staticTexts["Other versions"].exists)
  }

  func testAwakeSettingsOverride() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--welcome", "--idle-audit", "-tvAwakeHours", "0"]
    app.launch()
    let restored = app.descendants(matching: .any)["Idle restored"].firstMatch
    XCTAssertTrue(restored.waitForExistence(timeout: 6))
    XCTAssertEqual(restored.value as? String, "System default")
    remote.press(.down)
    XCTAssertTrue(restored.exists)
    // Change the stored setting on the same running scene, just as a listener would.
    app.launchArguments = [
      "--proof", "--controls", "--initial-gallery", "--idle-audit", "--short-idle-test",
    ]
    app.launch()
    func choose(_ label: String) {
      openWakePicker(app)
      let choice = app.cells[label]
      XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
      let direction: XCUIRemote.Button = app.cells["While open"].hasFocus ? .up : .down
      for _ in 0..<6 where !choice.hasFocus { remote.press(direction) }
      XCTAssertTrue(choice.hasFocus, app.debugDescription)
      // tvOS pops the picker on a change. Use Back for an existing preference.
      remote.press(choice.buttons.firstMatch.isSelected ? .menu : .select)
      XCTAssertTrue(app.cells["Keep TV awake"].waitForExistence(timeout: 5), app.debugDescription)
      remote.press(.menu)
      XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5), app.debugDescription)
    }
    choose("While open")
    let awake = app.descendants(matching: .any)["Idle disabled"].firstMatch
    XCTAssertTrue(awake.waitForExistence(timeout: 6))
    XCTAssertEqual(awake.value as? String, "While open")
    XCTAssertFalse(restored.waitForExistence(timeout: 10))
    XCTAssertTrue(awake.exists)
    choose("4 hours")
    XCTAssertTrue(awake.waitForExistence(timeout: 4))
    XCTAssertEqual(awake.value as? String, "4 hours")
    XCTAssertTrue(restored.waitForExistence(timeout: 12))
    XCTAssertEqual(app.state, .runningForeground)
  }

  func testImmersiveRoundTrip() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--initial-gallery"]
    app.launch()
    let expand = app.buttons["More"]
    let clean = app.descendants(matching: .any)["kinetic-ink"].firstMatch
    XCTAssertTrue(clean.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertFalse(expand.exists)
    XCTAssertEqual(app.buttons.count, 0)
    capture("OpensOnArt")
    remote.press(.select)
    XCTAssertTrue(expand.waitForExistence(timeout: 5))
    XCTAssertFalse(app.descendants(matching: .any)["Playing on Kitchen speaker"].firstMatch.exists)
    XCTAssertFalse(app.staticTexts["Aksara"].exists)
    XCTAssertTrue(
      app.descendants(matching: .any)["kinetic-ink"].waitForExistence(timeout: 4),
      app.debugDescription)
    let layer = app.descendants(matching: .any)["kinetic-ink"].firstMatch
    let analysis = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", "MiniLM"), object: layer)
    XCTAssertEqual(XCTWaiter.wait(for: [analysis], timeout: 12), .completed, app.debugDescription)
    capture("Player")
    for _ in 0..<3 where !expand.hasFocus { remote.press(.up) }
    XCTAssertTrue(expand.hasFocus, app.debugDescription)
    capture("Expand")
    remote.press(.select)
    XCTAssertTrue(app.buttons["Focus"].wait(for: \.hasFocus, toEqual: true, timeout: 4))
    XCTAssertEqual(app.buttons["Playing on"].value as? String, "Kitchen speaker")
    XCTAssertTrue(app.buttons["Go to playlists"].exists)
    capture("PlayerMenu")
    remote.press(.select)
    XCTAssertTrue(expand.waitForNonExistence(timeout: 3))
    XCTAssertEqual(app.buttons.count, 0)
    XCTAssertFalse(app.descendants(matching: .any)["Playing on Kitchen speaker"].firstMatch.exists)
    capture("Performance")
    remote.press(.select)
    XCTAssertTrue(expand.waitForExistence(timeout: 4))
    remote.press(.select)
    XCTAssertTrue(expand.waitForNonExistence(timeout: 4))
    XCTAssertFalse(app.buttons["Focus"].exists)
    XCTAssertEqual(app.buttons.count, 0)
    remote.press(.select)
    move(app, to: "More", dir: .up)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Focus"].wait(for: \.hasFocus, toEqual: true, timeout: 4))
    XCTAssertEqual(app.buttons["Playing on"].value as? String, "Kitchen speaker")
    XCTAssertTrue(app.buttons["Go to playlists"].exists)
    capture("PlayerMenu")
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
    XCTAssertFalse(platter.exists)
    chooseMode(app, from: "Gallery", to: "World")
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
    app.launchArguments = ["--proof", "--initial-gallery", "--immersive", "--tour", "--idle-audit", "--handoff"]
    app.launch()
    XCTAssertTrue(
      app.descendants(matching: .any)["Idle disabled"].firstMatch.waitForExistence(timeout: 10),
      app.debugDescription)
    for _ in 0..<5 {
      try await Task.sleep(for: .seconds(25))
      XCTAssertEqual(app.state, .runningForeground)
      XCTAssertTrue(app.descendants(matching: .any)["Idle disabled"].firstMatch.exists)
      XCTAssertEqual(app.buttons.count, 0)
      XCTAssertFalse(app.descendants(matching: .any)["Playing on Terrace"].firstMatch.exists)
    }
    capture("Awake")
    remote.press(.menu)
    XCTAssertTrue(
      app.descendants(matching: .any)["Idle disabled"].firstMatch.waitForExistence(timeout: 5),
      app.debugDescription)
    XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5))
  }

  func testHandoffDuringPerformance() async throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--initial-gallery", "--immersive", "--handoff"]
    app.launch()
    XCTAssertTrue(
      app.descendants(matching: .any)["kinetic-ink"].firstMatch.waitForExistence(timeout: 5))
    XCTAssertFalse(app.descendants(matching: .any)["Playing on Kitchen speaker"].firstMatch.exists)
    let newOutput = app.descendants(matching: .any)["Playing on Terrace"].firstMatch
    XCTAssertFalse(newOutput.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(app.buttons.count, 0)
    capture("Handoff")
    remote.press(.select)
    move(app, to: "More", dir: .up)
    XCTAssertFalse(newOutput.exists)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Playing on"].waitForExistence(timeout: 4))
    XCTAssertEqual(app.buttons["Playing on"].value as? String, "Terrace")
  }

  private func chooseMode(_ app: XCUIApplication, from old: String, to next: String) {
    move(app, to: "More", dir: .up)
    remote.press(.select)
    let mode = app.buttons["Mode"]
    move(app, to: "Mode", dir: .down)
    XCTAssertTrue(mode.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    XCTAssertEqual(mode.value as? String, old)
    XCTAssertTrue(app.buttons[old].waitForExistence(timeout: 3), app.debugDescription)
    XCTAssertTrue(mode.hasFocus)
    remote.press(.left)
    XCTAssertTrue(app.buttons[old].wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    XCTAssertTrue(app.buttons[old].isSelected)
    let order = ["World", "Midnight", "Gallery"]
    if old != next {
      move(app, to: next, dir: order.firstIndex(of: next)! < order.firstIndex(of: old)! ? .up : .down)
    }
    if next == "Midnight" { capture("ModesTV") }
    remote.press(.select)
    XCTAssertTrue(app.buttons["More"].wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    XCTAssertFalse(mode.exists)
  }

  func testViewAndLyrics() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--tour", "--initial-gallery", "--controls"]
    app.launch()
    XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 6))
    XCTAssertEqual(app.buttons["Pause"].frame.midX, app.windows.firstMatch.frame.midX, accuracy: 3)
    XCTAssertFalse(app.buttons["Karaoke"].exists)
    XCTAssertFalse(app.buttons["Use scene"].exists)
    XCTAssertFalse(app.buttons["View · Gallery"].exists)
    var previous = "Gallery"
    for view in ["World", "Midnight", "Gallery"] {
      chooseMode(app, from: previous, to: view)
      previous = view
      capture(view)
    }
    XCTAssertFalse(app.buttons["Lyrics"].exists)
    remote.press(.select)
    move(app, to: "Lyrics", dir: .down)
    XCTAssertTrue(app.buttons["Sing along"].waitForExistence(timeout: 4), app.debugDescription)
    XCTAssertTrue(app.buttons["Lyrics"].hasFocus)
    capture("LyricsPreview")
    remote.press(.left)
    XCTAssertTrue(app.buttons["Sing along"].wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    capture("LyricTools")
    remote.press(.select)
    XCTAssertTrue(app.buttons["More"].wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    capture("Lyrics")
    move(app, to: "More", dir: .up)
    remote.press(.select)
    move(app, to: "Focus", dir: .up)
    remote.press(.select)
    XCTAssertTrue(app.buttons["More"].waitForNonExistence(timeout: 4))
    capture("Sing")
    remote.press(.menu)
    move(app, to: "More", dir: .up)
    chooseMode(app, from: "Gallery", to: "Gallery")
    remote.press(.select)
    move(app, to: "Mode", dir: .down)
    XCTAssertNotEqual(app.buttons["Lyrics"].value as? String, "Reading")
  }

  func testTiming() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["--proof", "--tour", "--initial-gallery", "--controls"]
    app.launch()
    move(app, to: "More", dir: .up)
    remote.press(.select)
    move(app, to: "Lyrics", dir: .down)
    let lyrics = app.buttons["Lyrics"]
    XCTAssertTrue(lyrics.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    capture("Options")
    XCTAssertTrue(app.buttons["Earlier"].waitForExistence(timeout: 3))
    remote.press(.select)
    XCTAssertTrue(app.buttons["Choose another recording…"].waitForExistence(timeout: 4), app.debugDescription)
    XCTAssertTrue(app.buttons["Shuffle"].exists)
    remote.press(.down)
    move(app, to: "Later", dir: .right)
    remote.press(.select)
    let adjust = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '0.1 s later'")).firstMatch
    XCTAssertTrue(adjust.waitForExistence(timeout: 3), app.debugDescription)
    capture("Timing")
    remote.press(.left)
    XCTAssertTrue(app.buttons["Reset"].hasFocus)
    remote.press(.select)
    XCTAssertTrue(adjust.waitForNonExistence(timeout: 3))
    remote.press(.menu)
    XCTAssertTrue(lyrics.wait(for: \.hasFocus, toEqual: true, timeout: 4))
    remote.press(.menu)
    XCTAssertTrue(app.buttons["More"].wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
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
    XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 8), app.debugDescription)
    move(app, to: "More", dir: .up)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Playing on"].waitForExistence(timeout: 4))
    XCTAssertEqual(app.buttons["Playing on"].value as? String, "Terrace")
    remote.press(.menu)
    move(app, to: "Pause", dir: .down)
    move(app, to: "Next", dir: .right)
    remote.press(.select)
    let current = app.descendants(matching: .any)["track-clock"].firstMatch
    XCTAssertTrue(current.wait(for: \.exists, toEqual: true, timeout: 4))
    try await Task.sleep(for: .milliseconds(1150))
    XCTAssertTrue(current.label.contains("Cerulean") == true, app.debugDescription)
    XCTAssertFalse(app.descendants(matching: .any)["Playing on Terrace"].firstMatch.exists)
    capture("Next")
    move(app, to: "Previous", dir: .left)
    remote.press(.select)
    try await Task.sleep(for: .milliseconds(1300))
    XCTAssertTrue(current.label.contains("After Rain") == true, app.debugDescription)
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
    let heading = app.descendants(matching: .any)["track-clock"].firstMatch
    XCTAssertTrue(heading.waitForExistence(timeout: 7), app.debugDescription)
    let reached = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", "North Shore"), object: heading)
    await fulfillment(of: [reached], timeout: 7)
    try await Task.sleep(for: .milliseconds(540))
    XCTAssertTrue(heading.label.contains("North Shore") == true, app.debugDescription)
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
