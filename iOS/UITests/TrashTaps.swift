import UIKit
import XCTest

// The Trash with real touches: deleting, taking back, putting back and deleting for good.
extension Hands {
    var trashRow: XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Trash, '")).firstMatch }
    func text(_ start: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@",start)).firstMatch }
    static let trashScreens = [("trash","list"),("trash","bin"),("trash","thrown"),("trash","picture"),("full","delete"),("trash","forGood"),("trash","emptying"),("full","offer")]
    func walkTrash(_ more: [String] = []) { for (scenario,screen) in Self.trashScreens { open(scenario,screen,more); walk("\(scenario)-\(screen)") } }
    // One question, in plain words, with the strong button on the safe side
    func question(_ title: String,_ words: [String],_ name: String) {
        wait(app.staticTexts[title],"the question \(title)",3); sleep(1); keep(name); measure(name)
        let all = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator:" ")
        for word in words { XCTAssert(all.contains(word),"\(title) says nothing of \(word)") }
    }
}

extension Taps {
    // T-129: the button is at the end of the page, asks once, and one touch takes the card back.
    func testTrashDeleteAndTakeBack() {
        open("full","item"); wait(app.buttons["Copy Number"],"the page"); let copy = app.buttons["Copy Number"].frame
        let delete = app.buttons["Delete Card"]; XCTAssertFalse(delete.isHittable && delete.frame.minY-copy.maxY < 200,"Delete is close to Copy")
        reach(delete); sleep(1); keep("1page-end"); XCTAssertGreaterThanOrEqual(delete.frame.height,56); delete.tap()
        question("Delete Harbor Bank?",["Trash","30 days","put it back"],"2question"); press("Keep")
        XCTAssert(app.staticTexts["Delete Harbor Bank?"].waitForNonExistence(timeout:3)); XCTAssert(delete.exists,"Keep left the page")
        delete.tap(); wait(app.staticTexts["Delete Harbor Bank?"],"the question again",3); press("Delete")
        wait(row("Cedar Travel Rewards"),"the list",5); sleep(1); XCTAssertFalse(row("Harbor Bank").exists,"it is still in the list")
        let back = app.buttons["Put Back"]; wait(back,"the offer",3); XCTAssertGreaterThanOrEqual(back.frame.height,56); keep("3offer")
        sleep(12); XCTAssert(back.exists,"the offer went away by itself")
        back.tap(); wait(row("Harbor Bank"),"the card again",5); XCTAssertFalse(app.buttons["Put Back"].exists || trashRow.exists,"something of the Trash is left"); sleep(1); keep("4back")
    }
    // T-132: neither the list nor its search has it, and the Trash does.
    func testTrashSearch() {
        open("trash","list"); wait(trashRow,"the way to the Trash"); XCTAssertEqual(trashRow.label,"Trash, 3 items and 1 picture")
        let search = app.textFields["Search"]; search.tap(); search.typeText("Cedar"); sleep(1); keep("1search")
        XCTAssertFalse(row("Cedar Travel Rewards").exists || trashRow.exists,"the search finds a deleted card")
        search.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:5)+"Harbor"); wait(row("Harbor Bank"),"a card that is there",3)
    }
    // T-130 and T-50: it opens covered, can be shown, and Put Back opens it in the list.
    func testTrashPutBack() throws {
        open("trash","list"); wait(trashRow,"the way to the Trash"); reach(trashRow); trashRow.tap(); wait(app.staticTexts["Trash"],"the Trash"); sleep(1); keep("1trash")
        XCTAssertEqual(row("Cedar Travel Rewards").label,"Cedar Travel Rewards, 30 days left"); XCTAssertEqual(row("Back picture").label,"Back picture, of Harbor Bank, 27 days left")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'The Very Long Name'")).firstMatch.label,"The Very Long Name of a Regional Community Credit Union, 1 day left")
        row("Cedar Travel Rewards").tap(); let covered = app.buttons["Number, covered"]; wait(covered,"the covered number"); sleep(1); keep("2covered")
        hides("in the Trash",["4716000098763306","552"]); XCTAssertFalse(app.buttons["Edit"].exists,"it can be edited in the Trash")
        covered.tap(); wait(app.buttons["Number"],"the number",2); leaveAndReturn(); wait(covered,"covered again after the lock"); hides("after the lock",["4716000098763306"])
        press("Put Back"); wait(app.buttons["Copy Number"],"its page in the list",5); wait(app.buttons["Edit"],"Edit",2); sleep(1); keep("3back")
        press("All Items"); wait(row("Cedar Travel Rewards"),"the list",3); reach(trashRow); XCTAssertEqual(trashRow.label,"Trash, 2 items and 1 picture")
    }
    // T-131: a picture that was taken out can be looked at and comes back.
    func testTrashPicture() {
        open("full","edit"); wait(tile("Front"),"the form"); act("Front","Remove Picture"); wait(app.buttons["Keep Picture"],"the choice",2); press("Save")
        wait(app.buttons["Back picture"],"the page",5); XCTAssertFalse(app.buttons["Front picture"].exists); press("All Items"); reach(trashRow); XCTAssertEqual(trashRow.label,"Trash, 1 picture"); trashRow.tap()
        row("Front picture").tap(); wait(app.buttons["Front picture"],"its page",3); sleep(1); keep("1picture"); app.buttons["Front picture"].tap()
        wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture"); sleep(1); keep("2open"); press("Close")
        press("Put Back"); wait(app.buttons["Back picture"],"the card",5); XCTAssert(app.buttons["Front picture"].exists,"the picture is not back"); sleep(1); keep("3back")
    }
    // T-136 and T-145: each asks once, names what goes, and afterward nothing is left.
    func testTrashForGood() {
        open("trash","bin"); wait(row("Cedar Travel Rewards"),"the Trash"); row("Cedar Travel Rewards").tap(); wait(app.buttons["Delete for Good"],"the page"); press("Delete for Good")
        question("Delete Cedar Travel Rewards for good?",["2 pictures","cannot be undone","exported"],"1for-good"); press("Keep"); wait(app.buttons["Put Back"],"the page again",3)
        press("Delete for Good"); wait(app.staticTexts["Delete Cedar Travel Rewards for good?"],"the question again",3); press("Delete for Good")
        wait(row("Alex\u{2019}s Passport"),"the Trash again",5); sleep(1); XCTAssertFalse(row("Cedar Travel Rewards").exists); keep("2gone")
        let empty = app.buttons["Empty the Trash"]; reach(empty); empty.tap(); question("Empty the Trash?",["2 items and 1 picture","Passport","back picture of Harbor Bank","cannot be undone","exported"],"3empty"); press("Keep Them")
        XCTAssert(row("Alex\u{2019}s Passport").exists); empty.tap(); wait(app.staticTexts["Empty the Trash?"],"the question again",3); press("Empty Trash")
        wait(row("Harbor Bank"),"the list",5); sleep(1); XCTAssertFalse(trashRow.exists,"something is left in the Trash"); keep("4empty")
    }
    // From the form, with changes that were not saved
    func testTrashFromForm() {
        open("full","edit"); let notes = field("Notes"); wait(app.buttons["Save"],"the form"); reach(notes); notes.tap(); notes.typeText("More. "); press("Done")
        let delete = app.buttons["Delete Card"].firstMatch; reach(delete); sleep(1); keep("1form-end"); press("Delete Card")
        question("Delete Harbor Bank?",["30 days","is not kept"],"2question"); press("Keep"); XCTAssert(app.buttons["Save"].waitForExistence(timeout:3),"the form is gone")
        press("Delete Card"); wait(app.staticTexts["Delete Harbor Bank?"],"the question again",3); press("Delete"); wait(app.buttons["Put Back"],"the offer",5); XCTAssertFalse(app.buttons["Save"].exists || row("Harbor Bank").exists); sleep(1); keep("3list")
    }
    // On the real vault files: deleted, a new start of the app, and it is still in the Trash and comes back.
    func testTrashFiles() {
        open("files","list",["-fresh","YES"]); wait(app.buttons["Get Started"],"the first start"); press("Get Started"); passPinOffer(); wait(emptyList,"the empty list")
        addFromEmpty(); reach(field("Card")); field("Card").tap(); field("Card").typeText("Trash Bank"); press("Next"); field("Number").typeText(number); press("Done"); press("Save"); wait(app.buttons["Copy Number"],"the page")
        let delete = app.buttons["Delete Card"]; reach(delete); delete.tap(); wait(app.staticTexts["Delete Trash Bank?"],"the question",3); press("Delete"); wait(trashRow,"the Trash",5); keep("1deleted")
        open("files"); wait(trashRow,"the Trash after a new start"); XCTAssertFalse(row("Trash Bank").exists); trashRow.tap(); row("Trash Bank").tap(); wait(app.buttons["Put Back"],"its page"); press("Put Back"); wait(app.buttons["Copy Number"],"the card",5)
        open("files"); wait(row("Trash Bank"),"the card after a new start"); XCTAssertFalse(trashRow.exists); keep("2back")
    }
    func testTrashLock() {
        open("full","offer"); wait(app.buttons["Put Back"],"the offer"); leaveAndReturn(); wait(trashRow,"the list after the lock"); XCTAssertFalse(app.buttons["Put Back"].exists,"the offer outlived the lock")
        reach(trashRow); trashRow.tap(); wait(row("Harbor Bank"),"it in the Trash",3); leaveAndReturn(); wait(row("Harbor Bank"),"the Trash after the lock"); press("All Items"); wait(row("Cedar Travel Rewards"),"the list",3)
    }
    // T-156 to T-158 for the new screens. Each picture has to be looked at.
    func testTrashTargets() { walkTrash() }
    func testTrashDark() { walkTrash(["-look","dark"]) }
    func testTrashLargeText() { walkTrash(big) }
    func testTrashLargeTextDark() { walkTrash(big+["-look","dark"]) }
    func testTrashLargerText() { walkTrash([big[0],"UICTContentSizeCategoryXXXL"]) }
}

extension Pad {
    // The list stays beside the Trash, and what is touched there opens in the same place.
    func testPadTrash() {
        for (name,way) in [("upright",UIDeviceOrientation.portrait),("side",.landscapeLeft)] {
            turn(way); open("trash","list",["-touch","YES"]); wait(trashRow,"the way to the Trash"); trashRow.tap()
            let cedar = row("Cedar Travel Rewards"); wait(cedar,"the Trash",3); sleep(1); keep("1\(name)"); XCTAssert(row("Harbor Bank").isHittable && row("Harbor Bank").frame.maxX <= cedar.frame.minX,"not side by side, \(name)")
            cedar.tap(); wait(app.buttons["Put Back"],"its page",3); sleep(1); keep("2\(name)"); measure(name); press("Back to the Trash"); wait(cedar,"the Trash again",3)
            cedar.tap(); press("Put Back"); wait(app.buttons["Edit"],"the card",5); let delete = app.buttons["Delete Card"]; reach(delete); sleep(1); keep("3\(name)"); delete.tap()
            question("Delete Cedar Travel Rewards?",["30 days"],"4\(name)"); press("Delete"); wait(app.buttons["Put Back"],"the offer",5); sleep(1); keep("5\(name)"); press("Put Back"); wait(row("Cedar Travel Rewards"),"the card in the list",5)
        }
    }
    func testPadTrashTargets() { walkTrash(["-touch","YES"]) }
    func testPadTrashDark() { walkTrash(["-look","dark"]) }
    func testPadTrashLargeText() { walkTrash(big) }
}
