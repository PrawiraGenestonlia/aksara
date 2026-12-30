import XCTest

#if !os(tvOS)
  extension XCUIElement {
    @MainActor fileprivate func activateArtControl() {
      #if os(macOS)
        click()
      #else
        tap()
      #endif
    }
  }
#endif

/// Exercise the real exhibition in the signed-out app. Keep provider traffic disabled.
@MainActor final class ExhibitionTests: XCTestCase {
  private let app = XCUIApplication()
  private func launch() {
    app.launchArguments = ["--proof", "--welcome"]
    app.launch()
  }

  private var ink: XCUIElement { app.descendants(matching: .any)["kinetic-ink"].firstMatch }

  private func capture(_ name: String) async throws {
    try await Task.sleep(for: .milliseconds(1100))
    #if os(macOS)
      let frame = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
    #else
      let frame = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    #endif
    frame.name = name
    frame.lifetime = .keepAlways
    add(frame)
  }

  #if os(tvOS)
    private let remote = XCUIRemote.shared
    private func press(_ name: String, _ direction: XCUIRemote.Button) {
      let target = app.buttons[name]
      XCTAssertTrue(target.waitForExistence(timeout: 5), app.debugDescription)
      for _ in 0..<6 where !target.hasFocus { remote.press(direction) }
      XCTAssertTrue(target.hasFocus, app.debugDescription)
      remote.press(.select)
    }
  #endif

  func testFollowNowPlaying() async throws {
    continueAfterFailure = false
    app.launchArguments = [
      "--proof", "--preview-library", "--metadata-proof", "--controls", "--initial-gallery",
      "--search-proof", "-automaticDirection", "YES", "-roomMode", "World", "-readAlong", "NO",
    ]
    app.launch()
    let viewer = "Live Gallery"
    let waiting = "Live Gallery"
    XCTAssertTrue(app.buttons[viewer].waitForExistence(timeout: 7))
    XCTAssertFalse(app.buttons["Recognize music"].exists)
    #if os(tvOS)
      press(viewer, .right)
    #else
      app.buttons[viewer].activateArtControl()
    #endif
    XCTAssertTrue(app.staticTexts[waiting].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Open library"].exists)
    #if os(macOS)
      XCTAssertTrue(app.buttons["More"].exists)
      XCTAssertFalse(app.buttons["Enter Full Screen"].exists || app.buttons["Exit Full Screen"].exists)
      XCTAssertFalse(app.buttons["Sign in to Spotify"].exists)
    #endif
    XCTAssertFalse(app.buttons["Share audio"].exists)
    XCTAssertFalse(app.buttons["Listen with microphone"].exists)
    XCTAssertFalse(app.buttons["Choose speaker"].exists)
    try await capture("WaitingForPlayer")
    // The report starts 21 seconds into the song. Matching the first line
    // would reveal a disconnected presentation clock.
    XCTAssertTrue(ink.wait(for: \.label, toEqual: "Lanterns drift across the bay", timeout: 23))
    // Exact lookup misses. The timed search returns a renamed cover collection
    // after the opening. The matching line and scene must appear automatically.
    let resolved = app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier == %@ AND value CONTAINS %@", "kinetic-ink", "Midnight Harbour"))
    XCTAssertTrue(resolved.firstMatch.waitForExistence(timeout: 4), app.debugDescription)
    XCTAssertTrue(app.buttons["Pause"].exists)
    XCTAssertFalse(app.buttons["Playlists"].exists)
    XCTAssertFalse(app.buttons["Playing on"].exists)
    XCTAssertTrue(app.buttons["More"].exists)
    XCTAssertFalse(app.buttons["Lyrics"].exists)
    XCTAssertFalse(app.buttons["Open Library"].exists)
    try await capture("FollowingPlayer")
    // The next track is paused. Its only timed result lists the guest in
    // the artist field and runs 2.877 s longer than the player reports.
    XCTAssertTrue(ink.wait(for: \.label, toEqual: "The ferry turns to silver", timeout: 20))
    XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.staticTexts[waiting].exists)
  }

  func testPrivacyBeforeEntry() throws {
    continueAfterFailure = false
    launch()
    #if os(tvOS)
      remote.press(.down)
      press("Privacy & credits", .right)
    #else
      app.buttons["Privacy & credits"].activateArtControl()
    #endif
    #if os(tvOS)
      XCTAssertFalse(app.buttons["Done"].exists)
    #else
      XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 6))
    #endif
    let privacy = app.staticTexts.containing(
      NSPredicate(format: "label CONTAINS %@", "Aksara doesn’t upload"))
    XCTAssertTrue(privacy.firstMatch.waitForExistence(timeout: 4), app.debugDescription)
    #if os(tvOS)
      remote.press(.menu)
    #else
      app.buttons["Done"].activateArtControl()
    #endif
    XCTAssertTrue(app.buttons["Enter exhibition"].waitForExistence(timeout: 5))
  }

  #if os(tvOS)
    // Run through a real 34-second boundary with no simulated clock or service.
    // Keep this walkthrough silent and limited to the public exhibition.
    func testUnattendedExhibition() async throws {
      continueAfterFailure = false
      launch()
      XCTAssertTrue(app.buttons["Enter exhibition"].waitForExistence(timeout: 10))
      try await Task.sleep(for: .seconds(5))
      press("Enter exhibition", .down)
      XCTAssertTrue(ink.waitForExistence(timeout: 6))
      try await Task.sleep(for: .seconds(5))
      press("View · World", .down)
      XCTAssertTrue(app.buttons["View · Midnight"].waitForExistence(timeout: 4))
      try await capture("FirstMidnight")
      try await Task.sleep(for: .seconds(4))
      press("View · Midnight", .left)
      XCTAssertTrue(app.buttons["View · Gallery"].waitForExistence(timeout: 4))
      try await Task.sleep(for: .seconds(6))
      press("View · Gallery", .left)
      press("Hide controls", .right)
      XCTAssertTrue(app.buttons["Write a line"].waitForNonExistence(timeout: 3))
      XCTAssertTrue(ink.wait(for: \.label, toEqual: "The sea keeps time", timeout: 23))
      try await Task.sleep(for: .seconds(26))
      XCTAssertFalse(app.buttons["Write a line"].exists)
      remote.press(.select)
      XCTAssertTrue(app.buttons["Write a line"].waitForExistence(timeout: 4))
      remote.press(.menu)
      XCTAssertTrue(app.buttons["Enter exhibition"].waitForExistence(timeout: 5))
    }
  #endif

  func testExhibitionBeforeSignIn() async throws {
    continueAfterFailure = false
    launch()
    let enter = app.buttons["Enter exhibition"]
    XCTAssertTrue(enter.waitForExistence(timeout: 10))
    #if os(macOS)
      XCTAssertTrue(app.buttons["Open Live Gallery"].exists)
      XCTAssertTrue(app.buttons["Sign in to Spotify"].exists)
    #else
      XCTAssertTrue(app.buttons["Open Live Gallery"].exists)
    #endif
    XCTAssertTrue(app.buttons["Privacy & credits"].exists)
    try await capture("Entrance")
    #if os(tvOS)
      press("Enter exhibition", .down)
    #else
      enter.activateArtControl()
    #endif
    XCTAssertTrue(ink.waitForExistence(timeout: 5))
    try await capture("FirstLight")
    #if os(tvOS)
      press("View · World", .down)
      press("View · Midnight", .left)
      press("Next artwork", .right)
    #else
      app.buttons["View · World"].activateArtControl()
      app.buttons["View · Midnight"].activateArtControl()
      app.buttons["Next artwork"].activateArtControl()
    #endif
    XCTAssertTrue(ink.wait(for: \.label, toEqual: "The sea keeps time", timeout: 5))
    try await capture("TideGallery")
    #if os(tvOS)
      press("View · Gallery", .left)
      remote.press(.playPause)
    #else
      app.buttons["View · Gallery"].activateArtControl()
      app.buttons["Pause exhibition"].activateArtControl()
    #endif
    XCTAssertTrue(app.buttons["Resume exhibition"].waitForExistence(timeout: 5))
    try await capture("TideWorld")
    #if os(tvOS)
      press("Hide controls", .right)
    #else
      app.buttons["Hide controls"].activateArtControl()
    #endif
    XCTAssertTrue(app.buttons["Write a line"].waitForNonExistence(timeout: 4))
    try await capture("Unframed")
    #if os(tvOS)
      remote.press(.select)
      XCTAssertTrue(app.buttons["Write a line"].waitForExistence(timeout: 5))
      remote.press(.menu)
    #else
      #if os(macOS)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
      #else
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      #endif
      app.buttons["Done"].activateArtControl()
    #endif
    XCTAssertTrue(enter.waitForExistence(timeout: 5))
  }

  #if !os(tvOS)
    func testPersonalWork() async throws {
      continueAfterFailure = false
      launch()
      let enter = app.buttons["Enter exhibition"]
      XCTAssertTrue(enter.waitForExistence(timeout: 10))
      enter.activateArtControl()
      let write = app.buttons["Write a line"]
      XCTAssertTrue(write.waitForExistence(timeout: 10))
      write.activateArtControl()
      let input = app.textFields.firstMatch
      XCTAssertTrue(input.waitForExistence(timeout: 5))
      input.activateArtControl()
      input.typeText("The last tram carries the rain home")
      app.buttons["Create art"].activateArtControl()
      XCTAssertTrue(
        ink.wait(for: \.label, toEqual: "The last tram carries the rain home", timeout: 12))
      try await capture("PersonalWork")
      app.buttons["Done"].activateArtControl()
      app.buttons["Enter exhibition"].activateArtControl()
      XCTAssertTrue(ink.wait(for: \.label, toEqual: "We rose before the sun", timeout: 6))
    }
  #endif
}
