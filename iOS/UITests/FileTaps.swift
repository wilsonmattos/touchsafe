import XCTest

// Files beside the pictures, on the iPhone and the iPad: the page, Apple's viewer, the share sheet and the form. Afterwards
// `bash iOS/sim.sh traces` looks for anything that stayed in the clear.
extension Taps {
    @objc func testFiles() { files() }
}
extension Pad {
    func testPadFiles() { files() }
}
extension Hands {
    func files() {
        open("mixed","item",["-kind","insurance","-toldSharing","YES"])
        let file = app.buttons.matching(identifier:"page file").firstMatch
        wait(file,"the file on the page"); reach(file); sleep(1); keep("1page"); measure("page with a file")
        XCTAssertEqual(file.label,"File Benefits Summary.pdf")
        XCTAssert((file.value as? String)?.hasPrefix("PDF, ") == true,"\(String(describing:file.value))")
        // Apple's viewer, and back
        file.tap()
        // Apple's viewer: the name of the file at the top, and a button that closes it
        let done = app.buttons["QLOverlayDoneButtonAccessibilityIdentifier"].firstMatch
        wait(done,"the viewer",10); sleep(2); keep("2viewer")
        XCTAssertFalse(app.buttons["Markup"].exists,"the file could be changed")
        if done.exists { done.tap() } else { keep("2no-viewer") }; wait(file,"the page again",5)
        // The share sheet, with the file under its own name and without Copy
        for _ in 0..<3 where !app.buttons["Share"].isHittable { app.swipeDown(velocity:.slow) }
        press("Share"); wait(app.staticTexts["Share which one?"],"the question",3); sleep(1); keep("3which")
        press("Benefits Summary.pdf")
        let sheet = app.otherElements["ActivityListView"].firstMatch
        wait(sheet,"the share sheet",10); sleep(2); keep("4sheet")
        let offered = Set((sheet.cells.allElementsBoundByIndex+sheet.buttons.allElementsBoundByIndex).map(\.label)); note("sheet: \(offered.sorted().joined(separator:" | "))")
        XCTAssertFalse(offered.contains("Copy"),"the sheet offers Copy")
        leaveAndReturn(); wait(file,"the page after the lock"); sleep(2); XCTAssertFalse(sheet.exists,"the sheet outlived the lock")
        // The form: the file as a tile, and what can be done with it
        press("Edit")
        let tile = app.buttons.matching(identifier:"form file").firstMatch
        wait(tile,"the file in the form"); reach(tile); sleep(1); keep("5form")
        tile.tap(); wait(app.buttons["Remove File"],"its choices",3); sleep(1); keep("6choices"); measure("file choices")
        press("Done")
        // Scanned pages are a file as well: Scan Pages is among the ways to add one.
        let add = app.buttons["Add Picture or File"]; reach(add); add.tap()
        let pages = app.buttons["Scan Pages"]; wait(pages,"Scan Pages among the choices",3); reach(pages); sleep(1); keep("7add"); measure("add choices")
        press("Cancel")
    }
}
