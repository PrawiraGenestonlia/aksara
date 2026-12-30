import XCTest

#if canImport(AppIntentsTesting) && targetEnvironment(simulator)
  import AppIntentsTesting
#endif

@MainActor final class DriveTests: XCTestCase {
  private func capture(_ title: String) {
    let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    image.name = title
    image.lifetime = .keepAlways
    add(image)
  }
  #if targetEnvironment(simulator)
    #if AKSARA_APPLE_MUSIC
      func testAppleMusicSwitchAndPlay() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--proof", "--preview-library", "--idle", "--initial-gallery"]
        app.launch()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8), app.debugDescription)
        settings.tap()
        let choose = app.buttons["choose-apple-music"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        capture("SourcePhone")
        choose.tap()
        let list = app.buttons["Homeward Mix, Juniper"]
        XCTAssertTrue(list.waitForExistence(timeout: 7), app.debugDescription)
        XCTAssertFalse(app.buttons["Choose speaker"].exists)
        capture("MusicShelfPhone")
        list.tap()
        let song = app.buttons.matching(
          NSPredicate(format: "label CONTAINS 'Quiet Crossing,' AND enabled == true")
        ).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 6), app.debugDescription)
        song.tap()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 6), app.debugDescription)
        let ink = app.descendants(matching: .any)["kinetic-ink"].firstMatch
        XCTAssertTrue(
          ink.wait(for: \.label, toEqual: "The ferry turns to silver", timeout: 5),
          app.debugDescription)
        XCTAssertTrue(app.buttons["Lyrics"].exists)
        capture("AppleGalleryPhone")
        pause.tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
        for view in ["Gallery", "World", "Midnight"] {
          let next = app.buttons["View · " + view]
          XCTAssertTrue(next.waitForExistence(timeout: 3), app.debugDescription)
          next.tap()
          XCTAssertEqual(ink.label, "The ferry turns to silver")
        }
        app.buttons["Lyrics"].tap()
        XCTAssertTrue(app.buttons["Sing along"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Wrong lyrics?"].exists)
        app.buttons["Later"].tap()
        XCTAssertTrue(app.staticTexts["0.1 s later"].waitForExistence(timeout: 3))
        app.buttons["Reset"].tap()
        app.buttons["Sing along"].tap()
        XCTAssertTrue(app.buttons["Lyrics"].wait(for: \.isSelected, toEqual: true, timeout: 4))
        app.buttons["View · Gallery"].tap()
        app.buttons["Play"].tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 3))
        app.buttons["Playback options"].tap()
        XCTAssertTrue(app.buttons["Picture in Picture"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["AirPlay"].exists)
        app.buttons["Repeat"].tap()
        XCTAssertTrue(
          app.buttons.matching(NSPredicate(format: "value == %@", "All")).firstMatch
            .waitForExistence(
              timeout: 3))
        app.buttons["Done"].tap()
        app.buttons["Next"].tap()
        let shelf = app.buttons["Record shelf"]
        XCTAssertTrue(
          app.buttons.matching(NSPredicate(format: "value == %@", "Salt Air, Paper Kite"))
            .firstMatch
            .waitForExistence(timeout: 4))
        XCTAssertTrue(ink.wait(for: \.label, toEqual: "A ripple on the water", timeout: 5))
        shelf.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 4))
        settings.tap()
        let back = app.buttons["choose-spotify"]
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        back.tap()
        XCTAssertTrue(
          app.buttons["Choose speaker"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(list.exists)
      }

      func testAppleMusicLyricsPreference() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--proof", "--apple-proof", "--apple-playing", "--initial-gallery"]
        app.launch()
        let ink = app.descendants(matching: .any)["kinetic-ink"].firstMatch
        XCTAssertTrue(ink.waitForExistence(timeout: 10))
        app.buttons["Playback options"].tap()
        app.buttons["Settings"].tap()
        let toggle = app.switches["Show lyrics"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.switches["Match art to lyrics"].exists)
        // SwiftUI exposes the entire form row as the switch. Hit the thumb.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.5)).tap()
        XCTAssertTrue(app.switches["Match art to lyrics"].waitForNonExistence(timeout: 4), app.debugDescription)
        app.buttons["Done"].tap()
        let enable = app.buttons["Show lyrics"]
        XCTAssertTrue(enable.waitForExistence(timeout: 4), app.debugDescription)
        enable.tap()
        XCTAssertTrue(ink.waitForExistence(timeout: 6), app.debugDescription)
      }

      func testAppleMusicAccessDenied() {
        let app = XCUIApplication()
        app.launchArguments = ["--proof", "--welcome", "--apple-denied"]
        app.launch()
        let choose = app.buttons["choose-apple-music"]
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        choose.tap()
        XCTAssertTrue(
          app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Allow access'")).firstMatch
            .waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Open Live Gallery"].exists)
      }

      func testAppleMusicPlaybackUnavailable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--proof", "--apple-proof", "--apple-unavailable"]
        app.launch()
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 8))
        app.buttons["Songs"].tap()
        let song = app.buttons["Homeward, Juniper"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        song.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(
          alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'active subscription'"))
            .firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(song.waitForExistence(timeout: 4))
        XCTAssertTrue(song.isEnabled)
        XCTAssertFalse(app.buttons["Choose speaker"].exists)
      }

      func testAppleMusicCatalog() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--proof", "--apple-proof"]
        app.launch()
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 8), app.debugDescription)
        app.buttons["Songs"].tap()
        app.buttons["Find"].tap()
        let catalog = app.segmentedControls.buttons["Apple Music"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 4))
        catalog.tap()
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("air")
        XCTAssertTrue(
          app.buttons["Salt Air, Paper Kite"].waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertFalse(app.buttons["Homeward, Juniper"].exists)
        capture("MusicCatalogPhone")
      }

    #else
      func testAppleMusicDisabled() {
        let app = XCUIApplication()
        app.launchArguments = [
          "--proof", "--preview-library", "--idle", "--apple-proof", "-musicSource", "Apple Music",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["Choose speaker"].waitForExistence(timeout: 8))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.switches["Show lyrics"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["choose-apple-music"].exists)
        XCTAssertFalse(app.buttons["choose-spotify"].exists)
      }
    #endif

    func testWelcomeAndRotate() throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--welcome"]
      app.launch()
      let preview = app.buttons["Enter exhibition"]
      XCTAssertTrue(preview.waitForExistence(timeout: 9), app.debugDescription)
      capture("WelcomePhone")
      preview.tap()
      let ink = app.descendants(matching: .any)["kinetic-ink"].firstMatch
      XCTAssertTrue(ink.waitForExistence(timeout: 9), app.debugDescription)
      capture("PreviewPhone")
      XCUIDevice.shared.orientation = .landscapeLeft
      defer { XCUIDevice.shared.orientation = .portrait }
      let done = app.buttons["Done"]
      XCTAssertTrue(done.waitForExistence(timeout: 4))
      capture("PreviewWide")
      done.tap()
      XCTAssertTrue(app.buttons["Open Live Gallery"].waitForExistence(timeout: 5))
      XCTAssertTrue(preview.wait(for: \.isHittable, toEqual: true, timeout: 5))
      XCTAssertTrue(
        app.windows.firstMatch.frame.contains(preview.frame), "Preview must fit in landscape")
      capture("WelcomeWide")
    }

    func testWriteAndExplore() {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--welcome"]
      app.launch()
      XCTAssertTrue(app.buttons["Privacy & credits"].waitForExistence(timeout: 8))
      app.buttons["Privacy & credits"].tap()
      XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
      capture("InformationPhone")
      app.buttons["Done"].tap()
      app.buttons["Enter exhibition"].tap()
      let ink = app.descendants(matching: .any)["kinetic-ink"].firstMatch
      XCTAssertTrue(ink.waitForExistence(timeout: 6))
      app.buttons["Next artwork"].tap()
      XCTAssertTrue(ink.wait(for: \.label, toEqual: "The sea keeps time", timeout: 5))
      app.buttons["Pause exhibition"].tap()
      app.buttons["View · World"].tap()
      XCTAssertTrue(app.buttons["View · Midnight"].waitForExistence(timeout: 4), app.debugDescription)
      capture("ExhibitionPhone")
      app.buttons["Hide words"].tap()
      XCTAssertTrue(app.buttons["Show words"].waitForExistence(timeout: 4))
      app.buttons["Write a line"].tap()
      let input = app.textFields.firstMatch
      XCTAssertTrue(input.waitForExistence(timeout: 5))
      input.tap()
      input.typeText("A field of stars")
      app.buttons["Create art"].tap()
      XCTAssertTrue(ink.wait(for: \.label, toEqual: "A field of stars", timeout: 10), app.debugDescription)
      capture("InscriptionPhone")
      app.buttons["Hide controls"].tap()
      XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 3))
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 4))
      app.buttons["Done"].tap()
      XCTAssertTrue(app.buttons["Enter exhibition"].waitForExistence(timeout: 4))
    }

    func testExhibitionFromShelf() {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--preview-library", "--idle"]
      app.launch()
      let enter = app.buttons["Enter exhibition"]
      XCTAssertTrue(enter.waitForExistence(timeout: 8))
      enter.tap()
      let done = app.buttons["Done"]
      XCTAssertTrue(done.waitForExistence(timeout: 5))
      done.tap()
      XCTAssertTrue(app.buttons["Choose speaker"].waitForExistence(timeout: 6))
      XCTAssertTrue(enter.exists)
    }

    func testFindBeyondLoadedPages() throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--idle", "--preview-library", "--paged"]
      app.launch()
      let find = app.buttons["Find"]
      XCTAssertTrue(find.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons["Load more"].exists)
      XCTAssertFalse(app.buttons["Daybreak Finale, Still Water"].exists)
      find.tap()
      let field = app.textFields.firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 4), app.debugDescription)
      field.tap()
      field.typeText("Daybreak")
      let hit = app.buttons["Daybreak Finale, Still Water"]
      XCTAssertTrue(hit.waitForExistence(timeout: 8), app.debugDescription)
      XCTAssertFalse(app.staticTexts["No matches on these shelves."].exists)
      capture("FoundOnPageFour")
      hit.tap()
      XCTAssertTrue(app.buttons["Play playlist"].waitForExistence(timeout: 5))
      app.buttons["Find"].firstMatch.tap()
      let track = app.textFields.firstMatch
      track.tap()
      track.typeText("Daybreak")
      XCTAssertTrue(
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Finale'")).firstMatch
          .waitForExistence(timeout: 8), app.debugDescription)
      capture("FoundTrack")
    }
    func testLyricsDisplays() throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--controls", "--initial-gallery"]
      app.launch()
      let menu = app.buttons["More"]
      XCTAssertTrue(menu.waitForExistence(timeout: 12), app.debugDescription)
      menu.tap()
      XCTAssertTrue(app.buttons["AirPlay"].waitForExistence(timeout: 4), app.debugDescription)
      XCTAssertTrue(app.buttons["Picture in Picture"].exists)
      capture("LyricsOutputs")
      app.buttons["AirPlay"].tap()
      let show = app.buttons["Show fullscreen"]
      XCTAssertTrue(show.waitForExistence(timeout: 4), app.debugDescription)
      capture("AirPlayHelp")
      show.tap()
      XCTAssertTrue(menu.waitForNonExistence(timeout: 4))
      XCTAssertTrue(
        app.descendants(matching: .any)["kinetic-ink"].firstMatch.waitForExistence(timeout: 4))
      capture("CleanStage")
    }

    func testWorldMovie() async throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      for background in [false, true] {
        app.launchArguments = [
          "--proof", "--controls", "--study-pair", "-studyPair", "54",
          "-roomMode", "World", "-readAlong", "NO", "--video-print"
        ] + (background ? ["--background-print"] : [])
        app.launch()
        let film = app.descendants(matching: .any)["picture-proof"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 10), app.debugDescription)
        let title = background ? "WorldBackground" : "WorldMetal"
        try await Task.sleep(for: .seconds(2))
        let first = film.screenshot()
        capture(title)
        try await Task.sleep(for: .seconds(4))
        let second = film.screenshot()
        XCTAssertNotEqual(first.pngRepresentation, second.pngRepresentation,
          "The Picture in Picture video should advance")
        capture(title + "Later")
        app.terminate()
      }
    }

    func testPictureInPicture() async throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--controls", "--initial-gallery"]
      app.launch()
      let menu = app.buttons["More"]
      XCTAssertTrue(menu.waitForExistence(timeout: 12))
      menu.tap()
      let launch = app.buttons["Picture in Picture"]
      XCTAssertTrue(launch.waitForExistence(timeout: 5))
      try XCTSkipUnless(launch.isEnabled, "This simulator has no PiP host")
      launch.tap()
      try await Task.sleep(for: .seconds(6))
      capture("PictureOnPlayer")
      XCTAssertFalse(app.alerts.firstMatch.exists, app.debugDescription)
      XCUIDevice.shared.press(.home)
      try await Task.sleep(for: .seconds(3))
      capture("PictureOnHome")
      app.activate()
      XCTAssertTrue(menu.waitForExistence(timeout: 6), app.debugDescription)
      menu.tap()
      let close = app.buttons["Close Picture in Picture"]
      if close.waitForExistence(timeout: 3) { close.tap() }
      XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testFocusAndDeviceOptions() {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--controls", "--initial-gallery", "--preview-library"]
      app.launch()
      XCTAssertTrue(app.buttons["Live Gallery"].waitForExistence(timeout: 8))
      app.buttons["Live Gallery"].tap()
      let more = app.buttons["More"]
      XCTAssertTrue(more.waitForExistence(timeout: 8), app.debugDescription)
      let artwork = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      artwork.tap()
      XCTAssertTrue(more.waitForNonExistence(timeout: 3))
      artwork.tap()
      XCTAssertTrue(more.waitForExistence(timeout: 3))
      more.tap()
      app.buttons["Focus"].tap()
      XCTAssertTrue(more.waitForNonExistence(timeout: 3))
      XCTAssertFalse(app.buttons["Pause"].exists)
      artwork.tap()
      XCTAssertTrue(more.waitForExistence(timeout: 3))
      more.tap()
      app.buttons["Playing on"].tap()
      XCTAssertTrue(app.buttons["Refresh devices"].waitForExistence(timeout: 4), app.debugDescription)
      XCTAssertTrue(app.buttons["Terrace"].exists)
      app.buttons["Done"].tap()
      XCTAssertTrue(more.waitForExistence(timeout: 4))
      more.tap()
      app.buttons["Advanced Settings"].tap()
      XCTAssertTrue(app.buttons["Privacy & credits"].waitForExistence(timeout: 4))
      app.buttons["Done"].tap()
      more.tap()
      app.buttons["Go to playlists"].tap()
      XCTAssertTrue(app.buttons["Playlists"].waitForExistence(timeout: 5), app.debugDescription)
    }

    func testPortraitPlayback() throws {
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--tour", "--initial-gallery", "--controls"]
      app.launch()
      let more = app.buttons["More"]
      XCTAssertTrue(more.waitForExistence(timeout: 8), app.debugDescription)
      XCTAssertFalse(app.buttons["Lyrics"].exists)
      let screen = app.windows.firstMatch.frame
      XCTAssertFalse(app.buttons["Hide controls"].exists)
      let origin = more.frame
      XCTAssertGreaterThan(origin.midX, screen.midX)
      XCTAssertLessThan(origin.midY, screen.midY)
      XCTAssertFalse(app.buttons["Mode"].exists)
      XCTAssertFalse(app.buttons["View · Gallery"].exists)
      XCTAssertEqual(app.buttons["Pause"].frame.midX, screen.midX, accuracy: 2)
      XCTAssertFalse(app.buttons["Playlists"].exists)
      XCTAssertFalse(app.buttons["Playing on"].exists)
      XCTAssertFalse(app.buttons["Go to playlists"].exists)
      capture("Portrait")
      more.tap()
      XCTAssertTrue(app.buttons["Focus"].waitForExistence(timeout: 4))
      XCTAssertTrue(app.buttons["Go to playlists"].exists)
      XCTAssertTrue(app.buttons["Advanced Settings"].exists)
      XCTAssertEqual(app.buttons["Playing on"].value as? String, "Kitchen speaker")
      capture("PlayerMenu")
      let tools = app.buttons["Lyrics"]
      XCTAssertTrue(tools.waitForExistence(timeout: 4))
      tools.tap()
      XCTAssertTrue(app.buttons["Earlier"].waitForExistence(timeout: 3))
      XCTAssertTrue(app.buttons["Choose another recording…"].exists)
      XCTAssertFalse(app.buttons["Shuffle"].exists)
      capture("PortraitTools")
      app.buttons["Sing along"].tap()
      XCTAssertTrue(more.waitForExistence(timeout: 3))
      more.tap()
      XCTAssertTrue(tools.waitForExistence(timeout: 4))
      XCTAssertEqual(tools.value as? String, "Reading")
      var current = "Gallery"
      for mode in ["Gallery", "World", "Midnight", "Gallery", "World"] {
        let picker = app.buttons["Mode"]
        XCTAssertTrue(picker.waitForExistence(timeout: 4))
        XCTAssertEqual(picker.value as? String, current)
        picker.tap()
        let choice = app.buttons[mode]
        XCTAssertTrue(choice.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons[current].isSelected)
        if mode == "Midnight" { capture("ModesPhone") }
        choice.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Mode"].exists)
        XCTAssertEqual(more.frame.midX, origin.midX, accuracy: 1)
        XCTAssertEqual(more.frame.midY, origin.midY, accuracy: 1)
        current = mode
        more.tap()
      }
      XCTAssertTrue(app.buttons["Mode"].waitForExistence(timeout: 4))
      XCTAssertEqual(app.buttons["Mode"].value as? String, "World")
      XCTAssertNotEqual(app.buttons["Lyrics"].value as? String, "Reading")
      app.buttons["Done"].tap()
      capture("WorldPhone")
    }
  #endif

  func testDriveSetup() throws {
    #if targetEnvironment(simulator)
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--idle", "--preview-library"]
      app.launch()
      XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10), app.debugDescription)
      app.buttons["Settings"].tap()
      let link = app.buttons["carplay-settings"]
      XCTAssertTrue(link.waitForExistence(timeout: 5), app.debugDescription)
      link.tap()
      let lock = app.switches["Allow while locked"].firstMatch
      XCTAssertTrue(lock.waitForExistence(timeout: 5), app.debugDescription)
      XCTAssertTrue(
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'drive with Aksara'"))
          .firstMatch.exists)
      capture("CarSetup")
      let item = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Favorite'")).firstMatch
      XCTAssertTrue(item.exists, app.debugDescription)
      item.tap()
      let mix = try XCTUnwrap(
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Night drive'"))
          .allElementsBoundByIndex.last)
      XCTAssertTrue(mix.waitForExistence(timeout: 6), app.debugDescription)
      capture("CarRecords")
      mix.tap()
      XCTAssertTrue(lock.waitForExistence(timeout: 5), app.debugDescription)
      XCTAssertTrue(
        item.label.contains("Night drive")
          || (item.value as? String)?.contains("Night drive") == true, app.debugDescription)
      capture("CarFavorite")
      let output = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Car player'"))
        .firstMatch
      output.tap()
      XCTAssertTrue(app.buttons["Terrace"].waitForExistence(timeout: 6), app.debugDescription)
      capture("CarOutput")
      app.buttons["Terrace"].tap()
      app.buttons["Automatic"].tap()
      app.navigationBars.buttons["BackButton"].firstMatch.tap()
      XCTAssertTrue(lock.waitForExistence(timeout: 4))
      item.tap()
      app.buttons["Controls only"].tap()
      XCTAssertTrue(lock.waitForExistence(timeout: 4))
      XCTAssertFalse(item.label.contains("Night drive"))
    #else
      throw XCTSkip("Offline sample library is simulator only")
    #endif
  }
  func testSystemWidget() async throws {
    #if targetEnvironment(simulator)
      continueAfterFailure = false
      let app = XCUIApplication()
      app.launchArguments = ["--proof", "--preview-library", "--idle"]
      app.launch()
      XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 8))
      XCUIDevice.shared.press(.home)
      let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
      let icon = home.icons["Aksara"].firstMatch
      guard icon.waitForExistence(timeout: 3), icon.isHittable else {
        throw XCTSkip("Run on a simulator with Aksara visible on the current Home Screen.")
      }
      let convert = icon.value as? String != "Widget"
      if convert {
        icon.press(forDuration: 1.5)
        let small = home.buttons["Small widget"]
        XCTAssertTrue(small.waitForExistence(timeout: 3))
        small.tap()
      }
      let play = home.buttons["Play or pause"].firstMatch
      XCTAssertTrue(play.waitForExistence(timeout: 8))
      XCTAssertTrue(home.buttons["Previous"].firstMatch.exists)
      XCTAssertTrue(home.buttons["Next"].firstMatch.exists)
      capture("DashboardWidget")
      play.tap()
      let confirmation = home.staticTexts["Demo only"].firstMatch
      XCTAssertTrue(confirmation.waitForExistence(timeout: 6), home.debugDescription)
      XCTAssertTrue(home.staticTexts["Controls"].firstMatch.waitForNonExistence(timeout: 3))
      // Wait for the system's widget transition to finish before taking the proof.
      try await Task.sleep(for: .seconds(2))
      XCTAssertTrue(confirmation.exists)
      capture("Action")
      XCTAssertTrue(home.staticTexts["Controls"].firstMatch.waitForExistence(timeout: 15))
      XCTAssertNotEqual(app.state, .runningForeground)
      #if canImport(AppIntentsTesting)
        if #available(iOS 27.0, *) {
          // Run through the OS without a microphone or a real music account.
          let definitions = IntentDefinitions(bundleIdentifier: "local.aksara.phone")
          try await definitions.intents["StartDriveIntent"].makeIntent().run()
          XCTAssertTrue(confirmation.waitForExistence(timeout: 6))
          XCTAssertNotEqual(app.state, .runningForeground)
          try await Task.sleep(for: .seconds(2))
          capture("Shortcut")
        }
      #endif
      if convert {
        icon.press(forDuration: 1.5)
        let restore = home.buttons["App icon"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 3))
        restore.tap()
      }
    #else
      throw XCTSkip("Keep the system widget test on the offline simulator")
    #endif
  }
}
