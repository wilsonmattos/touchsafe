import notify
import UIKit
import XCTest

// The iPhone. Run with: bash iOS/sim.sh test [testName]
final class Taps: Hands {
    func testHarness() { open(); wait(row("Harbor Bank"),"the list"); keep("list") }

    // T-18 and T-19: one touch opens the card, one more copies its number or fills the screen.
    func testTwoTouches() {
        open(); wait(row("Harbor Bank"),"the list"); row("Harbor Bank").tap()
        let copy = app.buttons["Copy Number"]
        wait(copy,"Copy",3); XCTAssert(copy.isHittable); copy.tap()
        wait(app.buttons["Copied"],"the check mark",2); keep("1copied")
        hides("after copying",[number])
        XCTAssertEqual(pasted(),number)
        open(); wait(row("Harbor Bank"),"the list"); row("Harbor Bank").tap()
        let front = app.buttons["Front picture"]; wait(front,"Front",3); XCTAssert(front.isHittable); front.tap()
        let picture = app.descendants(matching:.any)["picture"].firstMatch
        wait(picture,"the picture",5); sleep(1); keep("2picture")
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(picture.frame.width,screen.width,accuracy:1); XCTAssertGreaterThan(picture.frame.height,screen.height*0.7)
        for _ in 0..<2 { app.buttons["Larger"].tap(); sleep(1) }; keep("3larger")
        app.buttons["Smaller"].tap(); app.buttons["Turn"].tap(); sleep(1); keep("4turned")
        press("Back"); sleep(1); keep("5back"); app.buttons["Close"].tap()
        wait(copy,"the card again",3)
    }
    // T-21: covered until Show, then large, in groups and in the same place.
    func testReveal() {
        open("full","amex"); let covered = app.buttons["Number, covered"]; wait(covered,"the covered number"); sleep(1); keep("1covered")
        hides("covered",["371200345641007","3712003456","7315"])
        let before = app.buttons["Share Picture"].frame; press("Show"); let shown = app.buttons["Number"]; wait(shown,"the number",2); sleep(1); keep("2shown")
        XCTAssertEqual(shown.value as? String,"3 7 1 2, 0 0 3 4 5 6, 4 1 0 0 7")
        XCTAssertEqual(app.buttons["Share Picture"].frame,before,"the buttons moved away from the finger"); measure("American Express")
        XCTAssertEqual(app.buttons["Copy 4-digit code (front)"].value as? String,"7 3 1 5"); XCTAssertEqual(app.buttons["Copy 3-digit code (back)"].value as? String,"2 6 4")
        press("Cover"); wait(covered,"covered again",2); hides("after Cover",["371200345641007","7315"])
        press("Show"); wait(shown,"the number",2); leaveAndReturn(); wait(covered,"covered again after leaving"); hides("after leaving",["371200345641007","7315"])
    }
    // T-50: as text the whole number is nowhere before Show, not for VoiceOver on every way to the page and back, and
    // not for an eye on a card without pictures. What is printed on a picture can be read there: that was decided.
    func testNumberHidden() throws {
        let covered = app.buttons["Number, covered"], secrets = [number,"00001234","12344821"]
        func check(_ when: String) throws {
            wait(covered,"\(when): the covered number"); hides(when,secrets+["407"]); XCTAssertEqual(app.buttons["Copy Security code"].value as? String,"covered",when)
            keep(when.replacingOccurrences(of:" ",with:"-"))
        }
        // It comes and goes while pages move, so the screen is also read on the way.
        func moving(_ when: String) { for _ in 0..<3 { hides(when+", moving",secrets) } }
        open(); wait(row("Harbor Bank"),"the list"); hides("the list",secrets); XCTAssert(try read().contains("4821"),"the end is not in the list")
        row("Harbor Bank").tap(); moving("opening"); try check("opened")
        press("Copy Number"); hides("copying",secrets); app.buttons["Copy Security code"].tap(); hides("copying the code",secrets+["407"])
        func show() throws { press("Show"); wait(app.buttons["Number"],"Show",2); sleep(1); XCTAssertEqual(app.buttons["Number"].value as? String,"4 5 3 9, 0 0 0 0, 1 2 3 4, 4 8 2 1") }
        try show(); app.buttons["Front picture"].tap(); wait(app.buttons["Close"],"the picture"); press("Close"); moving("after a picture"); try check("after a picture")
        try show(); press("Edit"); wait(app.buttons["Save"],"the form"); sleep(1); hides("the form",secrets+["407"])
        press("Cancel"); moving("after the form"); try check("after the form")
        press("Edit"); wait(app.buttons["Save"],"the form"); let notes = field("Notes"); reach(notes); notes.tap(); notes.typeText("More. "); press("Done"); press("Save"); moving("after saving"); try check("after saving")
        try show(); leaveAndReturn(); moving("unlocking"); try check("after unlocking")
        try show(); press("All Items"); wait(row("Harbor Bank"),"the list",3); row("Harbor Bank").tap(); moving("coming back"); try check("coming back")
        // With an eye: a card that has no picture, in the list, on its page and in its form.
        func eye(_ when: String) throws { let seen = try read(); keep("plain-"+when.replacingOccurrences(of:" ",with:"-")); XCTAssert(seen.contains("7754"),"\(when): the end is not in view: \(seen)"); for secret in ["5291","4321","118"] { XCTAssertFalse(seen.contains(secret),"\(when): \(secret) is on the screen") } }
        func seen() throws { press("Show"); wait(app.buttons["Number"],"Show",2); sleep(1); let all = try read(); XCTAssert(all.contains("5291") && all.contains("118"),"the reader would not see it: \(all)") }
        open(); wait(row("Juniper Credit Union"),"the list"); sleep(1); try eye("the list"); row("Juniper Credit Union").tap(); wait(covered,"the plain card"); sleep(1); try eye("opened")
        try seen(); press("Edit"); wait(app.buttons["Save"],"the form"); sleep(1); try eye("the form"); press("Cancel"); wait(covered,"after the form"); sleep(1); try eye("after the form")
        try seen(); leaveAndReturn(); wait(covered,"after unlocking"); sleep(1); try eye("after unlocking")
        // A document has no end to show, and says what its dots are.
        open("mixed","passport"); wait(app.buttons["Passport number, covered"],"the passport"); sleep(1); hides("the passport",["X04417290","04417290"])
        XCTAssert(try read().contains("Passportnumber"),"the dots do not say what they are")
        press("Show"); wait(app.buttons["Passport number"],"the number",2); sleep(1); keep("passport-shown"); XCTAssertEqual((app.buttons["Passport number"].value as? String)?.filter { $0.isLetter || $0.isNumber },"X04417290")
        // In the form a PIN and a Social Security number are covered as well, and so are the number and codes beside them.
        // The picture of a Social Security card shows its number, so there it is veiled as well, above and in its tile.
        func unread(_ when: String) throws { let seen = try read(); keep("form-ssn-"+when); for part in ["912","5678"] { XCTAssertFalse(seen.contains(part),"the form, \(when): \(part) can be seen") } }
        for (kind,cover,secrets) in [("card","PIN, covered",[number,"407","4073"]),("socialSecurity","Social Security number, covered",["912345678"]),("otherID","PIN, covered",["5168","D415702883910"])] {
            open("every","edit",["-kind",kind]); wait(app.buttons["Save"],"\(kind): the form"); sleep(2)
            if kind == "socialSecurity" { try unread("top") }
            let covered = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",cover)).firstMatch
            reach(covered); wait(covered,"\(kind): \(cover)",3); keep("form-"+kind); hides("\(kind): the form",secrets)
            if kind == "socialSecurity" { reach(tile("Front")); sleep(1); try unread("tile") }
        }
    }
    // T-51, and T-83 for the 30 seconds.
    func testCopyField() {
        open("full","item"); let copy = app.buttons["Copy Security code"]; wait(copy,"Copy for the code"); copy.tap()
        let copiedSign = app.buttons["Copied Security code"]; wait(copiedSign,"the check mark",2); keep("copied")
        XCTAssertEqual(copiedSign.value as? String,"covered"); hides("after copying",["407"])
        let types = UIPasteboard.general.types
        XCTAssert(types.contains("public.utf8-plain-text") && types.contains("org.nspasteboard.ConcealedType") && types.contains("org.nspasteboard.TransientType"),"\(types)")
        let copied = Date()
        XCTAssertEqual(pasted(),"407")
        while UIPasteboard.general.hasStrings, Date().timeIntervalSince(copied) < 40 { usleep(500_000) }
        let seconds = Date().timeIntervalSince(copied); note("gone after \(Int(seconds)) seconds"); XCTAssert(seconds > 20 && seconds < 34,"gone after \(seconds) seconds")
    }
    // T-52: the phone is shown with its spaces and copied without them.
    func testCopyWithoutSpaces() {
        open("full","item"); let phone = app.buttons["Copy Issuer phone"]; wait(phone,"the phone"); XCTAssertEqual(phone.value as? String,"800 555 0142"); phone.tap()
        wait(app.buttons["Copied Issuer phone"],"the check mark",2); XCTAssertEqual(pasted(),"8005550142")
    }
    // T-43: an American Express is read into its two codes, and both are compared on the page that asks.
    func testAmexReview() {
        for look in ["light","dark"] {
            open("empty","scanned",["-amex","YES","-look",look])
            wait(app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Check '")).firstMatch,"what was read",150); sleep(1); press("Save")
            wait(app.staticTexts["Is this right?"],"the page that compares",3); sleep(2); keep("amex-review-\(look)")
            for (name,value) in [("4-digit code (front)","7 3 1 5"),("3-digit code (back)","2 6 4")] {
                let line = app.descendants(matching:.any)["\(name), check this"].firstMatch
                for _ in 0..<4 where !line.exists || !line.isHittable { press("More"); sleep(1) }
                XCTAssert(line.exists && line.value as? String == value,"\(name): \(line.exists ? line.value ?? "" : "missing")")
            }
            keep("amex-review-\(look)-end")
        }
    }
    // The phone: its own button calls and a second one copies. The call itself is not made here.
    func testPhoneLine() {
        for look in ["light","dark"] {
            open("full","item",["-look",look]); let call = app.buttons["Call Issuer phone"], copy = app.buttons["Copy Issuer phone"]
            wait(call,"the call button"); wait(copy,"the copy button",2); reach(call); sleep(1); keep("phone-line-\(look)")
            XCTAssertEqual(call.value as? String,"800 555 0142"); XCTAssert(call.frame.height >= 52 && copy.frame.width >= 52 && copy.frame.height >= 52,"too small: \(call.frame) \(copy.frame)")
            XCTAssert(call.frame.maxX <= copy.frame.minX+1,"the copy button is not beside the number"); copy.tap()
            wait(app.buttons["Copied Issuer phone"],"the check mark",2); XCTAssertEqual(pasted(),"8005550142")
        }
    }
    // T-88: two touches from the page, a word the first time, and Save Image and Copy in the sheet.
    func testShare() {
        app.launchArguments = ["-demo","full","-screen","item","-toldSharing","NO"]; app.launch()
        wait(app.buttons["Share Picture"],"Share"); press("Share Picture"); wait(app.staticTexts["Share which picture?"],"the question",3); sleep(1); keep("1which"); measure("which")
        press("Back"); wait(app.staticTexts["The picture leaves TouchSafe"],"the word",3); sleep(1); keep("2word"); measure("the word"); press("Share")
        let sheet = app.otherElements["ActivityListView"].firstMatch; wait(sheet,"the share sheet"); wait(app.cells["Print"].firstMatch,"its actions"); keep("3sheet")
        // All of it, and only what is inside: the page behind it has a Copy button of its own.
        if app.cells["View More"].exists { app.cells["View More"].tap(); sleep(1); keep("3sheet-open") }
        let offered = Set((sheet.cells.allElementsBoundByIndex+sheet.buttons.allElementsBoundByIndex).map(\.label)); note("sheet: \(offered.sorted().joined(separator:" | "))")
        XCTAssert(offered.contains("Print"),"the actions cannot be read")
        XCTAssert(offered.contains("Save Image"),"the sheet does not offer Save Image"); XCTAssertFalse(offered.contains("Assign to Contact"),"the sheet offers Assign to Contact"); XCTAssert(offered.contains("Copy") || offered.contains("Copy Photo"),"the sheet does not offer Copy")
        app.launchArguments = ["-demo","full","-screen","item","-toldSharing","YES"]; app.launch()
        wait(app.buttons["Share Picture"],"Share"); press("Share Picture"); wait(app.staticTexts["Share which picture?"],"the question",3); sleep(1); press("Front"); if !sheet.waitForExistence(timeout:10) { keep("no-sheet"); XCTFail("no sheet after two touches") }
        sleep(7); XCTAssert(sheet.exists,"the sheet went away by itself")      // longer than the app waits for it to appear
        leaveAndReturn(); wait(app.buttons["Number, covered"],"the page after the lock"); sleep(2); keep("4after-lock"); XCTAssertFalse(sheet.exists,"the sheet outlived the lock")
        // And a lock just while it is coming up.
        press("Share Picture"); wait(app.staticTexts["Share which picture?"],"the question",3); press("Back"); leaveAndReturn(); wait(app.buttons["Number, covered"],"the page after a quick lock"); sleep(4); XCTAssertFalse(sheet.exists,"a late sheet came after the lock")
        app.buttons["Front picture"].tap(); wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture"); press("Share Picture"); wait(sheet,"the sheet over the picture"); sleep(1); keep("5over-picture")
    }
    func testShareTargets() { shareTargets() }
    // A plain file: the sheet has the same ways as before, and its top shows the app's sign and no page of the file.
    func testFileSheet() {
        open("mixed","fileShare",["-toldSharing","YES"]); let sheet = app.otherElements["ActivityListView"].firstMatch; wait(sheet,"the share sheet",20); wait(app.cells["Print"].firstMatch,"its actions"); sleep(2); keep("1sheet")
        if app.cells["View More"].exists { app.cells["View More"].tap(); sleep(1) }; keep("2open")
        note("file sheet: "+Set((sheet.cells.allElementsBoundByIndex+sheet.buttons.allElementsBoundByIndex).map(\.label)).sorted().joined(separator:" | "))
        note("top: "+app.navigationBars.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator:" | ")+" / "+sheet.staticTexts.allElementsBoundByIndex.prefix(4).map(\.label).joined(separator:" | "))
    }
    // Save Image, with an invented picture: iOS asks once and the app goes on, after a no and after a yes. Without the words in
    // Info.plist iOS would end it here.
    func testSaveImage() {
        app.resetAuthorizationStatus(for:.photos)
        for answer in ["Don","Allow"] {
            app.launchArguments = ["-demo","full","-screen","photo","-toldSharing","YES"]; app.launch()
            wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture"); press("Share Picture")
            let save = app.cells["Save Image"].firstMatch; wait(app.cells["Print"].firstMatch,"the sheet")
            if !save.exists, app.cells["View More"].exists { app.cells["View More"].tap() }
            for _ in 0..<3 where !save.waitForExistence(timeout:2) { app.otherElements["ActivityListView"].firstMatch.swipeUp(velocity:.slow) }
            wait(save,"Save Image"); guard save.exists else { keep("missing"); return }
            save.tap()
            let asks = home.alerts.firstMatch; let asked = asks.waitForExistence(timeout:10); keep("asked-\(answer)")
            XCTAssert(asked,"iOS does not ask"); if asked {
                note(asks.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator:" | "))
                asks.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",answer)).firstMatch.tap()
            }
            sleep(4); keep("after-\(answer)"); XCTAssertEqual(app.state,.runningForeground,"the app is gone after Save Image")
            XCTAssert(app.buttons["Share Picture"].exists || app.otherElements["ActivityListView"].exists,"the page is gone")
            app.terminate(); app.resetAuthorizationStatus(for:.photos)
        }
    }
    func testSettings() throws {
        func brightness() -> CGFloat {
            var pixel = [UInt8](repeating:0,count:4); let image = XCUIScreen.main.screenshot().image.cgImage!
            CGContext(data:&pixel,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(image,in:CGRect(x:0,y:0,width:1,height:1))
            return CGFloat(pixel[0])/255
        }
        open(); wait(app.buttons["Settings"],"Settings"); press("Settings"); wait(app.buttons["Match System"],"the choice"); sleep(1); keep("1settings"); measure("settings")
        // The version the project names, so that no release makes this out of date.
        let project = try String(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("../TouchSafe.xcodeproj/project.pbxproj"),encoding:.utf8)
        let version = String(try XCTUnwrap(project.firstMatch(of:/MARKETING_VERSION = ([0-9.]+);/),"the project names no version").1)
        XCTAssert(spoken().contains("Version \(version)"),"not the version \(version)")
        press("Dark"); sleep(1); keep("2dark"); let dark = brightness(); press("Light"); sleep(1); let light = brightness(); XCTAssert(dark < 0.35 && light > 0.65,"dark \(dark), light \(light)")
        press("Dark"); press("Done"); sleep(1); XCTAssertLessThan(brightness(),0.35); open(); wait(row("Harbor Bank"),"the list"); sleep(1); keep("3remembered"); XCTAssertLessThan(brightness(),0.35,"forgotten")
        press("Settings"); wait(app.buttons["Match System"],"the choice"); press("Match System"); XCTAssert(app.buttons["Match System"].isSelected); press("Done"); sleep(1); XCTAssertGreaterThan(brightness(),0.65,"it does not follow the system")
    }
    // The slice itself: a card with a picture, lock, unlock, a new start of the app, and both are there.
    // On the real vault files, with a key that asks nobody.
    func testSlice() throws { try slice("files") {} }
    // The same with nothing replaced: the key in the Secure Enclave and the question of Face ID, as far as the simulator has them.
    func testSliceFace() throws {
        faceID(enrolled:true)
        try slice("device") {
            let allow = self.home.buttons["OK"].exists ? self.home.buttons["OK"] : self.home.buttons["Allow"]
            if allow.exists { allow.tap() }
            notify_post("com.apple.BiometricKit_Sim.pearl.match")
        }
    }
    private func faceID(enrolled: Bool) {
        var token: Int32 = 0
        let name = "com.apple.BiometricKit.enrollmentChanged"
        notify_register_check(name,&token); notify_set_state(token,enrolled ? 1 : 0); notify_post(name); notify_cancel(token)
    }
    func slice(_ scenario: String,_ answer: @escaping () -> Void) throws {
        // Answers until the app is open. The question may take a moment to appear.
        func opened(_ e: XCUIElement,_ what: String) {
            for _ in 0..<40 { if e.exists { return }; answer(); if e.waitForExistence(timeout:0.5) { return } }
            keep("not-open"); XCTFail("not open: \(what). \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        try putPicture(); open(scenario,"list",["-fresh","YES"])
        wait(app.buttons["Get Started"],"the first start"); keep("1first"); press("Get Started"); passPinOffer(); opened(emptyList,"the first start")
        // With Face ID the offer of the Access PIN comes only once the question is answered, over the list that is already there.
        passPinOffer()
        guard emptyList.exists else { return }
        addFromEmpty(); wait(app.buttons["Paste"],"Paste"); sleep(1); app.buttons["Paste"].firstMatch.tap(); wait(app.buttons["Use Picture"],"the cutting page"); press("Use Picture")
        wait(tile("Front"),"the picture in the form"); reach(field("Card")); field("Card").tap(); field("Card").typeText("Slice Bank"); press("Next"); field("Number").typeText(number); press("Done")
        wait(app.buttons["Number, covered"],"the typed number is covered"); hides("typed",[number]); keep("2typed"); press("Save")
        wait(app.buttons["Copy Number"],"the page of the new card"); sleep(1); keep("3saved")
        func both(_ when: String) throws {
            press("Show"); wait(app.buttons["Number"],"\(when): the number",2); XCTAssertEqual(app.buttons["Number"].value as? String,"4 5 3 9, 0 0 0 0, 1 2 3 4, 4 8 2 1")
            app.buttons["Front picture"].tap(); wait(app.descendants(matching:.any)["picture"].firstMatch,"\(when): the picture"); sleep(1); keep(when)
            let seen = try read(); XCTAssert(seen.contains("DEMOCARD"),"\(when): not the picture: \(seen)"); press("Close")
        }
        leaveAndReturn(); opened(app.buttons["Number, covered"],"after the lock"); try both("4after-lock")
        open(scenario); opened(row("Slice Bank"),"after a new start"); row("Slice Bank").tap(); wait(app.buttons["Number, covered"],"the page"); try both("5after-start")
    }
    // T-33, with the screen read as an eye would. The open list is read first, so a blind reader cannot pass.
    func testCover() throws {
        open(); wait(row("Harbor Bank"),"the list"); sleep(1)
        let before = try read(); XCTAssert(before.contains("Harbor") && before.contains("4821"),"the reader sees nothing: \(before)")
        switcher(); keep("1switcher")
        let seen = try read(); note("switcher: \(seen.replacingOccurrences(of:"\n",with:" | "))")
        XCTAssert(seen.contains("TouchSafe"),"the app is not in the picture")
        // The search: the app's own page, which must be behind the cover even when it is already empty.
        XCTAssert(before.contains("Searchyouritems"),"the reader misses the search: \(before)")
        for word in ["Harbor","Northwind","4821","1007","Searchyouritems"] { XCTAssertFalse(seen.contains(word),"the app switcher shows \(word)") }
        app.activate(); wait(row("Harbor Bank"),"the list again")
        open("full","photo"); sleep(3); switcher(); keep("2switcher-picture")
        let picture = try read(); XCTAssertFalse(picture.contains("4539") || picture.contains("Harbor"),"the app switcher shows the picture")
    }
    // T-56, and the whole slice: a card with a picture, lock, unlock, both are there.
    func testFormKeeps() throws {
        try putPicture()
        open("empty"); wait(emptyList,"Add"); sleep(1); keep("1empty"); addFromEmpty()
        wait(app.buttons["Paste"],"Paste"); sleep(1); keep("2form"); app.buttons["Paste"].firstMatch.tap()
        wait(app.buttons["Use Picture"],"the cutting page"); sleep(1); keep("3cut"); app.buttons["Use Picture"].tap()
        wait(tile("Front"),"the picture in the form")
        wait(app.staticTexts["Nothing could be read from the pictures. You can type the details."],"that nothing was found",150); keep("4picture")
        reach(field("Card")); field("Card").tap(); field("Card").typeText("Test Bank"); keep("5typing")
        app.buttons["Next"].tap(); field("Number").typeText("371200345641007")
        app.buttons["Next"].tap(); field("Expiration").typeText("0329")
        wait(field("4-digit code (front)"),"the name for American Express",2); XCTAssert(field("3-digit code (back)").exists)
        app.buttons["Next"].tap(); field("4-digit code (front)").typeText("7315"); keep("6typed")
        leaveAndReturn()
        wait(app.buttons["Save"],"the form after the lock"); sleep(1); keep("7after-lock")
        hides("the form after the lock",["371200345641007","7315"]); XCTAssertEqual(field("Card").value as? String,"Test Bank")
        XCTAssertEqual(field("Expiration").value as? String,"03/29")
        press("Number, covered"); wait(field("Number"),"Show in the form",3); XCTAssertEqual((field("Number").value as? String)?.filter { $0 != " " },"371200345641007")
        if app.buttons["Done"].exists { press("Done") }
        wait(app.buttons["Save"],"Save"); app.buttons["Save"].tap()
        wait(app.buttons["Copy Number"],"the page of the new card"); sleep(1); keep("8saved")
        leaveAndReturn(); wait(app.buttons["Copy Number"],"the page after the lock"); XCTAssert(app.staticTexts["Test Bank"].exists)
        app.buttons["Front picture"].tap(); wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture after the lock"); sleep(1); keep("9picture")
    }
    func testCancelAsks() {
        open("full","edit"); wait(app.buttons["Cancel"],"the form"); sleep(1); keep("1edit"); hides("in the form",[number,"407"])
        press("Number, covered"); wait(field("Number"),"Show in the form",3); sleep(1); keep("1edit-shown"); XCTAssertEqual((field("Number").value as? String)?.filter { $0 != " " },number); hides("only the number was shown",["407"])
        press("Done"); wait(app.buttons["Number, covered"],"covered again after Done",3); hides("after Done",[number,"407"])
        reach(field("Notes")); field("Notes").tap(); field("Notes").typeText("More. "); press("Done"); wait(app.buttons["Cancel"],"Cancel"); press("Cancel")
        let ask = app.staticTexts["Discard your changes?"]; wait(ask,"the question",3); sleep(1); keep("2question"); measure("question"); press("Keep Editing")
        XCTAssert(ask.waitForNonExistence(timeout:3) && app.buttons["Save"].exists); press("Cancel"); wait(ask,"the question again",3); press("Discard")
        wait(app.buttons["Copy Number"],"the card",3); XCTAssertFalse(app.buttons["Save"].exists)
    }
    // T-61
    func testCrop() throws {
        open("full","cut"); wait(app.buttons["Use Picture"],"the cutting page"); sleep(2); keep("1whole")
        let corner = { (n: String) in self.app.descendants(matching:.any)[n].firstMatch }
        func drag(_ n: String,_ dx: CGFloat,_ dy: CGFloat) {
            let from = corner(n).coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            from.press(forDuration:0.1,thenDragTo:from.withOffset(CGVector(dx:dx,dy:dy)),withVelocity:200,thenHoldForDuration:0.2)
        }
        XCTAssertGreaterThanOrEqual(corner("topLeft").frame.width,52)
        let before = corner("topLeft").frame
        drag("topLeft",28,85); drag("bottomRight",-28,-155); sleep(1); keep("2cut")
        XCTAssertEqual(corner("topLeft").frame.midX,before.midX+28,accuracy:6); XCTAssertEqual(corner("topLeft").frame.midY,before.midY+85,accuracy:6)
        app.buttons["Turn right"].tap(); sleep(1); keep("3turned"); app.buttons["Turn left"].tap(); sleep(1)
        leaveAndReturn(); wait(app.buttons["Use Picture"],"the cutting page after the lock"); sleep(2); keep("4after-lock")
        app.buttons["Use Picture"].tap(); wait(tile("Front"),"the form"); sleep(1); keep("5form")
        act("Front","Turn or Cut"); wait(app.buttons["Use Picture"],"the cut picture again"); sleep(2); keep("6again")
        let read = try read(); XCTAssert(read.contains("Harbor"),"the card is not in the cut picture: \(read)")
    }
    func testReadFields() throws { try readFields() }
    func testReadLargest() { readLargest() }
    func testEveryKind() { everyKind() }
    func testReadDocuments() { readDocuments() }
    func testDocumentsLargest() {
        for (screen,kind) in [("kinds","card"),("add","passport"),("edit","license"),("edit","note"),("check","passport")] { for look in ["light","dark"] { open(screen == "edit" ? "mixed" : "empty",screen,big+["-kind",kind,"-look",look]); if screen == "check" { wait(app.staticTexts["Is this right?"],"the check",150) }; walk("\(screen)-\(kind)-\(look)") } }
    }
    // The way back from the cleaned picture to the one that was taken, and forward again.
    func testAsTaken() throws {
        open("empty","cleaned"); wait(app.buttons["As It Was Taken"],"the way back"); sleep(2); keep("1clean"); measure("the clean picture"); XCTAssert(try read().contains("CEDAR"),"the picture cannot be seen")
        press("As It Was Taken"); wait(app.buttons["Back to the Clean Picture"],"the way forward",3); sleep(2); keep("2taken"); press("Back to the Clean Picture"); wait(app.buttons["As It Was Taken"],"the way back",3)
        press("As It Was Taken"); sleep(1); press("Use Picture"); wait(tile("Front"),"the form"); sleep(1); keep("3form"); act("Front","Turn or Cut"); wait(app.buttons["Use Picture"],"the picture again"); sleep(1); XCTAssertFalse(app.buttons["As It Was Taken"].exists); keep("4again")
        for look in ["light","dark"] { open("empty","cleaned",big+["-look",look]); wait(app.buttons["As It Was Taken"],"the way back"); sleep(2); keep("5largest-\(look)"); measure("the largest letters") }
    }
    // T-62. The paste button is in testFormKeeps.
    func testImportPicture() {
        open("full","add"); wait(app.buttons["Choose from Photos"],"Photos"); sleep(1); app.buttons["Choose from Photos"].tap(); sleep(4); keep("1photos")
        // The system fills its picker in its own time, and a touch before that does nothing.
        for _ in 0..<4 where !app.buttons["Use Picture"].exists { app.coordinate(withNormalizedOffset:CGVector(dx:0.16,dy:0.45)).tap(); _ = app.buttons["Use Picture"].waitForExistence(timeout:6) }
        wait(app.buttons["Use Picture"],"the picture from Photos",12); sleep(1); keep("2photo"); press("Cancel")
        wait(app.buttons["Choose from Files"],"Files"); sleep(1); app.buttons["Choose from Files"].tap(); sleep(4); keep("3files")
        let file = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'Demo card'")).firstMatch
        if !file.waitForExistence(timeout:3) {
            app.buttons["Browse"].firstMatch.tap(); sleep(1)
            let place = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'On My iPhone'")).firstMatch
            if place.waitForExistence(timeout:3) { place.tap(); sleep(2) }; keep("4browse")
        }
        wait(file,"the made-up file"); file.tap()
        wait(app.buttons["Use Picture"],"the picture from the file",12); sleep(1); keep("5file")
    }
    // T-36, the drawn pictures: after a lock the app holds none.
    func testNothingHeld() {
        open("full","photo",["-count","YES"]); wait(app.buttons["Larger"],"the picture"); sleep(2); keep("1open")
        XCTAssertFalse(app.staticTexts["0 pictures held"].exists,"the count does not count")
        leaveAndReturn(); wait(app.buttons["Copy Number"],"the page"); wait(app.staticTexts["0 left at the last lock"],"an empty count: \(app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("left") })",3)
        XCTAssertFalse(app.buttons["Larger"].exists,"the picture opened by itself"); keep("2after")
    }
    // T-170 and T-171: the real pictures in the list, on the page and in the form, and 200 of them.
    func testPreviews() throws {
        open("mixed"); wait(row("Harbor Bank"),"the list"); sleep(2); keep("1list")
        // VoiceOver hears which picture it is, and nothing that is printed on it.
        hides("the list",[number,"00001234"]); row("Harbor Bank").tap(); wait(app.buttons["Front picture"],"the page"); sleep(2); keep("2page"); hides("the page",[number,"00001234","407"])
        XCTAssert(try read().contains("0000"),"the pictures cannot be seen"); XCTAssertEqual(app.buttons["Front picture"].value as? String ?? "","")
        press("Edit"); wait(app.buttons["Save"],"the form"); reach(tile("Back")); sleep(1); keep("3form"); press("Cancel")
        open("mixed","list",["-count","YES"]); wait(row("Harbor Bank"),"the list"); sleep(2); XCTAssertFalse(app.staticTexts["0 pictures held"].exists,"the count does not count")
        switcher(); let seen = try read(); XCTAssertFalse(seen.contains("Harbor") || seen.contains("PASSPORT"),"the app switcher shows a picture"); keep("4switcher"); app.activate()
        leaveAndReturn(); wait(row("Harbor Bank"),"the list again"); wait(app.staticTexts["0 left at the last lock"],"small pictures outlived the lock: \(app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("left") })",3)
    }
    func testManyPictures() {
        func facts() -> (pictures: Int,memory: Int,frame: Int) {
            let all = app.staticTexts.allElementsBoundByIndex.map(\.label), held = all.first { $0.hasSuffix("pictures held") } ?? "", rest = all.first { $0.contains("slowest frame") } ?? ""
            let n = rest.components(separatedBy:CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            return (Int(held.prefix { $0.isNumber }) ?? -1,n.first ?? -1,n.last ?? -1)
        }
        for scenario in ["full","many"] {
            let start = Date(); open(scenario,"list",["-count","YES"]); wait(scenario == "many" ? row("Demo Card 001") : row("Harbor Bank"),"the list"); note("\(scenario): the list after \(String(format:"%.1f",Date().timeIntervalSince(start))) s")
        }
        sleep(4); let before = facts(); note("at rest: \(before)"); keep("1top"); XCTAssertGreaterThan(before.pictures,3)
        var most = before
        for _ in 0..<12 { app.swipeUp(velocity:.fast); let now = facts(); most = (max(most.pictures,now.pictures),max(most.memory,now.memory),max(most.frame,now.frame)) }
        sleep(3); keep("2scrolled"); let after = facts(); note("after scrolling: \(after), the most on the way: \(most)")
        XCTAssert(row("Demo Card 001").exists == false && after.pictures < 420 && most.memory-before.memory < 250,"too much is kept: \(before), \(most)")
    }
    // Control Center only covers. What was open is there again, and a number is covered.
    func testOnlyCovered() {
        func lookAway() {
            let top = app.coordinate(withNormalizedOffset:CGVector(dx:0.92,dy:0.005))
            top.press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.92,dy:0.6))); sleep(2); keep("1control-center")
            XCTAssertEqual(app.state,.runningForeground)
            home.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.99)).press(forDuration:0.05,thenDragTo:home.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.6))); sleep(2)
        }
        open("full","photo"); let picture = app.descendants(matching:.any)["picture"].firstMatch; wait(picture,"the picture"); lookAway()
        wait(picture,"the picture after Control Center",3); keep("2picture")
        open("full","item"); wait(app.buttons["Number, covered"],"the number"); app.buttons["Number, covered"].tap(); wait(app.buttons["Number"],"uncovered",2); lookAway()
        wait(app.buttons["Number, covered"],"covered again",3)
    }
    // T-158
    func testVoiceOver() {
        open("full","item"); let covered = app.buttons["Number, covered"]; wait(covered,"the covered number")
        XCTAssertEqual(covered.value as? String ?? "",""); XCTAssertEqual(app.buttons["Copy Security code"].value as? String,"covered")
        hides("on the page",[number,"00001234","407"])
        covered.tap(); wait(app.buttons["Number"],"the number",2); XCTAssertEqual(app.buttons["Number"].value as? String,"4 5 3 9, 0 0 0 0, 1 2 3 4, 4 8 2 1")
        app.buttons["Number"].tap(); wait(covered,"covered again",2); hides("covered again",[number])
    }
    // T-156
    func testTargets() {
        for (scenario,screen) in [("full","list"),("full","item"),("full","amex"),("full","photo"),("full","filled"),("full","edit"),("full","cut"),("full","settings"),("full","share"),("mixed","passport"),("empty","list"),("first","list"),("unopenable","list")] {
            open(scenario,screen); walk("\(scenario)-\(screen)")
        }
    }
    // T-157. Each picture has to be looked at.
    private static let largest = [("full","list"),("mixed","list"),("full","amex"),("full","shown"),("full","photo"),("full","filled"),("full","edit"),("full","cut"),("full","settings"),("full","share"),("full","word"),
                                  ("mixed","passport"),("empty","list"),("first","list"),("lockedOut","list"),("unopenable","list"),("locked","list")]
    func testLargeText() { for (scenario,screen) in Self.largest { open(scenario,screen,big); walk("\(scenario)-\(screen)") } }
    func testLargeTextDark() { for (scenario,screen) in Self.largest { open(scenario,screen,big+["-look","dark"]); walk("\(scenario)-\(screen)") } }
    func testLargestWhole() throws { try largestWhole() }
    // The largest of the usual sizes, where everything still stands beside each other.
    func testLargerText() {
        for (scenario,screen) in [("full","list"),("full","amex"),("full","photo"),("full","filled"),("full","cut"),("unopenable","list")] {
            open(scenario,screen,[big[0],"UICTContentSizeCategoryXXXL"]); walk("\(scenario)-\(screen)")
        }
    }
    func testDoor() {
        for scenario in Self.problems {
            open(scenario); if scenario.hasPrefix("first"), scenario != "first" { wait(app.buttons["Get Started"],"Get Started"); app.buttons["Get Started"].tap() }
            sleep(2); keep(scenario); measure(scenario)
        }
        open("lockedOut"); wait(app.buttons["Enter Passcode"],"the passcode"); app.buttons["Enter Passcode"].tap(); wait(row("Harbor Bank"),"the list")
        open("unopenable"); wait(app.buttons["Start Again"],"Start Again"); press("Start Again")
        wait(app.staticTexts["Start again without these items?"],"the question",3); sleep(1); keep("question"); press("Start Empty")
        wait(app.buttons["Get Started"],"the first start",5); app.buttons["Get Started"].tap(); wait(app.staticTexts["Nothing here yet"],"the empty list")
    }
    // Back with the button, and with the swipe from the edge that everybody knows.
    func testBack() {
        open("full","item"); wait(app.buttons["All Items"],"the page"); app.buttons["All Items"].tap(); wait(row("Cedar Travel Rewards"),"the list",3)
        row("Juniper Credit Union").tap(); wait(app.buttons["Copy Number"],"the page",3); XCTAssertFalse(app.buttons["Front picture"].exists); sleep(1)
        app.coordinate(withNormalizedOffset:CGVector(dx:0.005,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.5)))
        sleep(1); XCTAssert(row("Cedar Travel Rewards").isHittable && !app.buttons["All Items"].exists,"the swipe does not go back")
    }
    func testRefused() {
        open("refuses","edit"); wait(app.buttons["Save"],"the form"); sleep(1); app.buttons["Save"].tap(); sleep(2); keep("1refused"); XCTAssert(app.buttons["Save"].exists)
        open("lostPhoto","item"); wait(app.buttons["Front picture"],"the page"); app.buttons["Front picture"].tap()
        wait(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH 'This picture did not open'")).firstMatch,"the reason",5); keep("2lost")
    }
}
