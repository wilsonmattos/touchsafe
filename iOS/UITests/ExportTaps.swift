import XCTest

// Export and import with real touches, the real vault files and the system's own file browser.
extension Hands {
    static let backupScreens = ["exporting","exported","stored","importing","sealed","brought"]
    func walkBackup(_ more: [String] = []) { for screen in Self.backupScreens { open("full",screen,more); walk("backup-\(screen)") } }
    private func type(_ words: String,_ field: String) { let f = app.secureTextFields[field]; wait(f,field,3); f.tap(); f.typeText(words) }
    // Where the file browser shows this device's own folder
    private func browse(_ device: String) {
        let place = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'On My \(device)'")).firstMatch
        if app.buttons["Browse"].firstMatch.exists, app.buttons["Browse"].firstMatch.isHittable { app.buttons["Browse"].firstMatch.tap(); sleep(1) }
        if place.waitForExistence(timeout:2), place.isHittable { place.tap(); sleep(1) }
    }
    // T-146, T-149, T-150, T-151 and T-464. Export asks Face ID first, after the File Password is right: the made-up key
    // of this scenario says yes at once, so the finished file is the proof that the question let it through.
    func exports(_ device: String) throws {
        try putPicture()
        open("files","list",["-fresh","YES"]); wait(app.buttons["Get Started"],"the first start"); press("Get Started"); passPinOffer(); wait(emptyList,"the empty list"); addFromEmpty()
        let paste = app.buttons["Paste"].firstMatch; wait(paste,"Paste"); paste.tap(); wait(app.buttons["Use Picture"],"the picture",12); press("Use Picture"); wait(tile("Front"),"the form",12)
        let card = field("Card"); reach(card); card.tap(); card.typeText("Export Bank"); press("Next"); field("Number").typeText(number); press("Done"); press("Save"); wait(app.buttons["Copy Number"],"the page",10)
        if app.buttons["All Items"].exists { press("All Items") }
        press("Settings"); let row = app.buttons["Export"].firstMatch; wait(row,"Export in Settings",5); sleep(1); keep("1settings"); measure("settings"); row.tap()
        wait(app.secureTextFields["New File Password"],"the page",5); measure("export"); press("Export"); wait(app.descendants(matching:.any)["problem"].firstMatch,"a word about the password",3)
        type("a made-up password 1\n","New File Password"); app.secureTextFields["The same File Password again"].typeText("a made-up password 1\n")
        wait(app.staticTexts["The File Is Ready"],"the finished file",30); sleep(1); keep("2ready"); press("Save the File"); sleep(3); keep("3browser"); browse(device); keep("4place")
        let save = app.buttons.matching(NSPredicate(format:"label IN {'Save','Move','Open'}")).firstMatch; wait(save,"the button of the system",5); save.tap()
        let replace = app.buttons["Replace"].firstMatch; if replace.waitForExistence(timeout:2) { replace.tap() }
        wait(app.staticTexts["The File Is Saved"],"the saved file",15); sleep(1); keep("5stored"); press("Done")
        // The card goes for good, and the file brings it back.
        press("Done"); let mine = self.row("Export Bank"); wait(mine,"the list",5); mine.tap(); let delete = app.buttons["Delete Card"]; reach(delete); delete.tap(); wait(app.staticTexts["Delete Export Bank?"],"the question",3); press("Delete")
        wait(trashRow,"the Trash",5); trashRow.tap(); wait(self.row("Export Bank"),"it in the Trash",3); self.row("Export Bank").tap(); wait(app.buttons["Delete for Good"],"its page",3); press("Delete for Good"); wait(app.staticTexts["Delete Export Bank for good?"],"the question",3); press("Delete for Good")
        wait(app.staticTexts["Nothing here yet"],"the empty list",5); press("Settings"); let into = app.buttons["Import"].firstMatch; wait(into,"Import in Settings",5); into.tap(); wait(app.buttons["Choose File"],"the page",3); press("Choose File"); sleep(3)
        let file = app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH 'TouchSafe 20'")).firstMatch; if !file.waitForExistence(timeout:3) { browse(device) }; keep("6choose"); wait(file,"the file",5); file.tap()
        wait(app.secureTextFields["File Password"],"the password",10); type("not this password\n","File Password"); let problem = app.descendants(matching:.any)["problem"].firstMatch; wait(problem,"a word about the wrong password",15); sleep(1); keep("7wrong"); XCTAssert(problem.label.contains("Nothing was changed"),problem.label)
        let secret = app.secureTextFields["File Password"]; secret.tap(); secret.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:20)+"a made-up password 1\n")
        wait(app.staticTexts["1 item came in"],"what came in",30); sleep(1); keep("8brought"); measure("brought"); press("Done"); press("Done"); wait(self.row("Export Bank"),"the card",5); self.row("Export Bank").tap()
        let picture = app.buttons["Front picture"]; wait(picture,"its picture",5); reach(picture); picture.tap(); wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture",10); sleep(1); keep("9picture")
    }
}
extension Taps {
    func testExport() throws { try exports("iPhone") }
    func testExportLargeText() { walkBackup(big) }
}
extension Pad {
    func testExport() throws { try exports("iPad") }
}
