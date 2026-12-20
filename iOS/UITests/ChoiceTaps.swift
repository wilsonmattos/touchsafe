import XCTest

// The question after changes made apart, with real touches.
extension Hands {
    private func starting(_ start: String) -> XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",start)).firstMatch }
    private var outcome: String { app.descendants(matching:.any)["outcome"].firstMatch.label }
    private var line: XCUIElement { app.buttons["Changed on two devices. Choose what to keep."] }
    // T-114, T-118, T-119, T-121, T-122 and T-128
    func chooses(_ device: String) {
        open("apart","list"); let bank = row("Harbor Bank"); wait(bank,"the list"); sleep(1); keep("1list")
        XCTAssert(bank.label.contains("changed on two devices"),"no sign on the row: \(bank.label)"); XCTAssertFalse(row("Juniper Credit Union").label.contains("two devices"))
        bank.tap(); wait(line,"the line on the page",3); measure("the page"); keep("2page")
        press("Copy Number"); wait(app.buttons["Copied"].firstMatch,"Copy still works",3); press("Edit"); wait(app.buttons["Save"],"Edit still works",5); press("Cancel")
        wait(line,"the line again",5); line.tap(); let mine = starting("Keep the text from this \(device)"), other = starting("Keep the text from iPad"); wait(mine,"the two texts",3); sleep(1); keep("3choose"); measure("the question")
        // Next to each other, with the same things in the same places, and covered
        XCTAssert(mine.frame.minY == other.frame.minY && !mine.frame.intersects(other.frame),"not next to each other: \(mine.frame) \(other.frame)")
        hides("the question",["4539000012347790","4539000012344821"])
        for text in [mine,other] { let said = text.value as? String ?? ""; XCTAssert(said.contains("Number: covered") && said.contains("Security code: covered") && !said.contains("407") && !said.contains("518"),"a text says \(said)") }
        XCTAssert(app.buttons["Pick One Text First"].exists,"it can be finished without a pick")
        other.tap(); XCTAssert(other.isSelected && !mine.isSelected,"the pick cannot be seen"); wait(app.buttons["Keep My Choice"],"the large button",2)
        // Leaving changes nothing
        press("Back without choosing"); wait(line,"the line after leaving",3); line.tap(); wait(app.buttons["Pick One Text First"],"nothing picked anymore",3)
        press("Show the numbers"); sleep(1); XCTAssert((other.value as? String ?? "").contains("7, 7 9 0") || (other.value as? String ?? "").contains("7 7 9 0"),"the number is not shown: \(other.value ?? "")"); keep("4shown")
        other.tap(); let only = app.buttons["Keep only the one from iPad"]; reach(only); sleep(1); keep("5pictures"); only.tap(); XCTAssert(only.isSelected)
        let words = outcome; XCTAssert(words.contains("Trash for 30 days") && words.contains("the text from this \(device)") && words.contains("1 picture"),"it does not say what goes: \(words)"); reach(app.descendants(matching:.any)["outcome"].firstMatch,4); sleep(1); keep("6outcome")
        press("Keep My Choice"); wait(app.buttons["Edit"],"the page",5); XCTAssert(line.waitForNonExistence(timeout:3),"it still asks"); sleep(1); keep("7done")
        if app.buttons["All Items"].exists { press("All Items") }
        reach(trashRow); wait(trashRow,"the Trash",3); XCTAssertEqual(trashRow.label,"Trash, 1 item and 1 picture")
        // Three texts, T-125
        open("apart","texts"); for each in ["this \(device)","iPad","Mac"] { let text = starting("Keep the text from \(each)"); reach(text); wait(text,each,3) }; sleep(1); keep("8three")
        let mac = starting("Keep the text from Mac"); mac.tap(); XCTAssert(outcome.contains("iPad") && outcome.contains("this \(device)"),outcome); press("Keep My Choice"); wait(app.buttons["Edit"],"the page",5)
        // Deleted there, and deleted here after all, T-126
        open("apart","dropped"); wait(app.buttons["Move it to the Trash"],"the answer"); sleep(1); keep("9deleted"); measure("deleted there")
        app.buttons["Move it to the Trash"].tap(); press("Keep My Choice"); wait(app.buttons["Put Back"],"the way back",5); XCTAssertFalse(row("Driver\u{2019}s License").exists); sleep(1); keep("10offer")
    }
    func walkChoice(_ more: [String] = []) { for screen in ["item","kept","texts","pictures","dropped"] { open("apart",screen,more); walk("apart-\(screen)") } }
}
extension Taps {
    func testChoose() { chooses("iPhone") }
    func testChooseLargeText() { walkChoice(big) }
    func testChooseLargeTextDark() { walkChoice(big+["-look","dark"]) }
}
extension Pad {
    func testChoose() { chooses("iPad") }
    func testChooseLargeText() { walkChoice(big) }
}
