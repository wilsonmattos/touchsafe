import XCTest

// Sharing with a person, with real touches and the made-up people of the demos (Core/DemoSharing.swift).
extension Taps {
    // T-631: Settings has People after Backup; the name, the people, Add Person and the code are there, and Done leaves.
    func testPeople() {
        open("full","list")
        wait(app.buttons["Settings"],"the list"); press("Settings")
        let people = app.buttons["People"]; reach(people); keep("1settings"); people.tap()
        wait(app.staticTexts["Jamie Rivera"],"the people"); XCTAssert(app.staticTexts["Alex Morgan"].exists,"no name"); keep("2people")
        press("Add Person"); wait(app.buttons["Show My Code"],"Add Person"); XCTAssert(app.buttons["Scan Their Code"].exists && app.buttons["Send My Card"].exists,"a way is missing"); keep("3add")
        app.buttons["Show My Code"].tap(); wait(app.images["person code"],"the code"); keep("4code")
        press("Done"); wait(app.buttons["Add Person"],"back at People"); press("Done")
        wait(app.buttons["People"],"Settings again")
    }
    // T-632: Share via TouchSafe on an item: what goes, then a person, then the page that counts down; Cancel leaves.
    func testShareViaTouchSafe() {
        open("full","item")
        let share = app.buttons["Share via TouchSafe"]; reach(share); share.tap()
        wait(app.staticTexts["Share via TouchSafe"],"the share page"); XCTAssert(app.buttons["Pictures"].exists && app.buttons["Notes"].exists,"no choice"); keep("1choice")
        app.buttons["Jamie Rivera"].firstMatch.tap()
        wait(app.staticTexts["Send Harbor Bank"],"the send page",15); sleep(1); keep("2send")
        XCTAssert(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH 'The copy here is erased in'")).firstMatch.exists,"no countdown")
    }
    // T-633: a share that came: the preview says who and what, without values, and Add Item adds it.
    func testReceivedShare() {
        open("full","received")
        wait(app.staticTexts["Shared With You"],"the preview"); XCTAssert(app.staticTexts["Jamie Rivera"].exists && app.staticTexts["1 picture"].exists,"the preview is wrong"); keep("1received")
        XCTAssertFalse(app.staticTexts["4539 0000 1234 4821"].exists,"a value shows before Add")
        press("Add Item"); XCTAssert(app.staticTexts["Shared With You"].waitForNonExistence(timeout:10),"not added"); keep("2added")
    }
}
