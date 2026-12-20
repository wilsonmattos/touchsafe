import XCTest

// Share Entry with real touches: what goes, the system's share sheet, and the one-time code.
extension Taps {
    private func ticked(_ title: String) -> String? { app.descendants(matching:.any).matching(NSPredicate(format:"label == %@",title)).firstMatch.value as? String }

    // From the page of a card: the choice, a change of it, Cancel, then the share sheet, and a lock that takes both away.
    func testShareEntry() throws {
        open("full","item"); let share = app.buttons["Share Entry"]; wait(share,"Share Entry on the page"); reach(share); keep("1page"); share.tap()
        wait(app.staticTexts["What goes"],"the choice",5); sleep(1); keep("2choice"); measure("the choice")
        XCTAssert(app.staticTexts["The copy becomes theirs. Later changes are not sent, and it cannot be taken back."].exists,"the plain words are missing")
        XCTAssertEqual(ticked("Pictures"),"Ticked"); XCTAssertEqual(ticked("Text"),"Always goes")
        press("Pictures"); XCTAssertEqual(ticked("Pictures"),"Not ticked"); press("Pictures"); XCTAssertEqual(ticked("Pictures"),"Ticked")
        hides("the choice",[number,"407"])
        press("Cancel"); sleep(1); XCTAssertFalse(app.staticTexts["What goes"].exists,"Cancel left it open"); XCTAssert(share.exists,"not back on the page")
        share.tap(); wait(app.staticTexts["What goes"],"the choice again",5); press("Share")
        // The system's sheet runs outside the app, so it is read from the screen. Nothing is chosen in it.
        wait(app.staticTexts["Choose AirDrop"],"the page under the share sheet",15); sleep(4); keep("3sheet")
        let seen = try read(); XCTAssert(seen.contains("TouchSafeEntry"),"the share sheet does not show the file: \(seen.prefix(200))")
        XCTAssertFalse(app.descendants(matching:.any)["entry code"].exists,"the code came without sending")
        // Leaving locks the app: the sheet, the page, the file and the key go, and no code comes.
        leaveAndReturn(); sleep(2); keep("4back")
        XCTAssertFalse(app.staticTexts["Choose AirDrop"].exists || app.staticTexts["What goes"].exists,"Share Entry stayed open after the lock")
        XCTAssertFalse(app.descendants(matching:.any)["entry code"].exists,"the code came after the lock")
        XCTAssertFalse(try read().contains("TouchSafeEntry"),"the share sheet stayed after the lock")
    }
    // The code after sending: large, with the words, and gone at Done.
    func testEntryCode() throws {
        open("full","entryCode"); let code = app.descendants(matching:.any)["entry code"]; wait(code,"the QR code")
        sleep(1); keep("1code"); measure("the code")
        XCTAssert(app.staticTexts["Scan this with TouchSafe on their device"].exists,"the words under the title are missing")
        XCTAssertGreaterThan(code.frame.width,app.windows.firstMatch.frame.width*0.6,"the code is small: \(code.frame)")
        hides("the code",[number,"Harbor Bank"])
        press("Done"); sleep(1); XCTAssertFalse(code.exists,"Done left the code on the screen"); keep("2done")
        // Behind the cover after leaving, and not there again on return.
        open("full","entryCode"); wait(code,"the QR code again"); leaveAndReturn(); sleep(1)
        XCTAssertFalse(code.exists && code.isHittable,"the code is back after the lock")
    }
}
