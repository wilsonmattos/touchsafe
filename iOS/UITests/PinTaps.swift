import XCTest

// The Access PIN with real touches: on the door after Face ID said no, after the faces changed, and when it is set.
extension Taps {
    private func typePin(_ pin: String,_ field: String = "Access PIN") { let f = app.secureTextFields[field]; wait(f,field,5); f.tap(); f.typeText(pin) }
    func testAccessPin() {
        open("failed","list",["-pin","YES"]); wait(app.buttons["Use Access PIN"],"the offer on the door"); sleep(1); keep("1door"); measure("door"); press("Use Access PIN")
        typePin("731406"); press("Open"); wait(app.staticTexts["That is not your Access PIN. Try again."],"what went wrong",5); sleep(1); keep("2wrong"); measure("entry")
        typePin("246810"); press("Open"); wait(row("Harbor Bank"),"the list",5); keep("3open")
        // After the faces changed the PIN opens in place of the Recovery Key.
        open("full","list",["-pin","YES","-icloud","newFace","-cloudOffered","YES"]); wait(app.buttons["Use Access PIN"],"the PIN beside the Recovery Key"); press("Use Access PIN")
        wait(app.buttons["Use Recovery Key"],"the way back to the Recovery Key"); typePin("246810"); press("Open"); wait(row("Harbor Bank"),"the list",5); keep("4newFace")
    }
    func testAccessPinSetup() {
        open("full","pinSetup"); wait(app.buttons["Not Now"],"the offer"); sleep(1); keep("1offer"); measure("setup")
        typePin("482915"); typePin("482916","The same PIN again"); press("Save"); wait(app.staticTexts["The two PINs are not the same."],"what went wrong",5); keep("2different")
        let again = app.secureTextFields["The same PIN again"]; again.tap(); again.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:8)+"482915"); press("Save")
        XCTAssert(app.buttons["Not Now"].waitForNonExistence(timeout:5),"the page stays"); wait(row("Harbor Bank"),"the list after the page",5); sleep(1); press("Settings"); let line = app.buttons["Access PIN"]; wait(line,"the row in Settings"); XCTAssertEqual(line.value as? String,"On"); sleep(1); keep("3settings"); measure("settings")
        line.tap(); wait(app.buttons["Turn Off Access PIN"],"the page"); press("Turn Off Access PIN"); wait(app.staticTexts["Turn off the Access PIN?"],"the question",3); press("Turn Off")
        sleep(1); XCTAssert(app.secureTextFields["Access PIN"].waitForExistence(timeout:3),"it is not off"); keep("4off")
    }
}
