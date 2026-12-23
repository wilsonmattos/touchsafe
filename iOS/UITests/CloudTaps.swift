import XCTest

// iCloud with real touches, against a made-up one: see DemoCloud.swift.
extension Hands {
    // What is in iCloud, and the screen to look at
    static let cloudScreens = [("off","cloud"),("new","cloud"),("ready","cloud"),("typed","cloud"),("other","cloud"),("older","cloud"),("on","settings"),("unsaved","password"),("on","devices"),("on","copies"),("on","off"),("on","erase"),("alone","erase"),("gone","settings"),("offline","list"),("on","item"),("newFace","list")]
    func sky(_ sky: String,_ screen: String = "list",_ more: [String] = []) { open("full",screen,["-icloud",sky,"-cloudOffered","YES"]+more) }
    func walkCloud(_ more: [String] = []) { for (state,screen) in Self.cloudScreens { sky(state,screen,more); walk("cloud-\(state)-\(screen)") } }
    func line(_ start: String) -> XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",start)).firstMatch }
    func type(_ password: String) { let box = app.textFields["Recovery Key"]; wait(box,"the field for the password"); box.tap(); box.typeText(password) }
    static let password = "demqa bcdef ghjkl mnpqr stuvw xyz23"
}

extension Taps {
    // T-91, T-93 and T-39: offered once, without a question about other devices, its password, and Not saved yet until it is.
    // T-461 and T-463: the new key is shown at once; opened again from Settings it is covered until Show Recovery Key,
    // which asks Face ID first (the made-up device says yes). Copy asks as well.
    func testCloudFirst() {
        open("full","list",["-icloud","new","-cloudOffered","NO"]); wait(app.staticTexts["Your items on all your devices"],"the offer"); sleep(1); keep("1offer"); measure("offer")
        XCTAssertFalse(app.buttons["Yes"].exists || app.buttons["No"].exists,"it asks about other devices")
        press("Turn On"); wait(app.staticTexts["Your Recovery Key"],"the password"); wait(app.buttons["Copy"],"Copy"); sleep(1); keep("2password"); press("Copy"); press("Later")
        wait(app.buttons["Settings"],"the list"); press("Settings"); let saved = line("Recovery Key"); reach(saved); XCTAssertEqual(saved.label,"Recovery Key, Not saved yet"); keep("3settings")
        saved.tap(); wait(app.buttons["Saved"],"the page again"); let show = app.buttons["Show Recovery Key"]; wait(show,"the key covered")
        XCTAssertFalse(app.buttons["Copy"].exists,"the key is shown without Face ID"); sleep(1); keep("4covered")
        show.tap(); wait(app.buttons["Copy"],"the key after Face ID"); XCTAssertFalse(show.exists,"Show stays after Face ID"); sleep(1); keep("5shown")
        press("Saved"); let kept = line("Recovery Key"); wait(kept,"saved"); XCTAssertEqual(kept.label,"Recovery Key"); sleep(1); keep("6saved")
    }
    // T-466 to T-469 with Face ID's sheet as on a real iPhone, which sends the app to inactive while it asks: Show keeps the
    // key in view after the yes, and Copy puts it on the clipboard and leaves it shown, also a key made a moment ago. A touch
    // on the key covers it again.
    // Every order that a device may use, see DemoFaceSheet: in front again before the answer, the answer first, the app back
    // 2.5 seconds after the answer (iPhones with the Dynamic Island since iOS 18.4), and the sheet only after the answer.
    func testCloudKeyFaceSheet() {
        let copied = app.staticTexts.matching(NSPredicate(format:"label == %@","Copied. Gone from the clipboard in 30 seconds.")).firstMatch
        func copies(_ what: String) {
            UIPasteboard.general.items = []; let before = UIPasteboard.general.changeCount
            press("Copy"); wait(copied,"the words after Copy (\(what))",8)
            XCTAssert(UIPasteboard.general.changeCount != before && UIPasteboard.general.hasStrings && UIPasteboard.general.types.contains("org.nspasteboard.ConcealedType"),"not on the clipboard (\(what)): \(UIPasteboard.general.types)")
            sleep(2); XCTAssert(app.buttons["Recovery Key"].exists && app.buttons["Copy"].exists && !app.buttons["Show Recovery Key"].exists,"Copy hid the key (\(what))")
        }
        for order in ["first","late","slow","after"] {
            sky("unsaved","password",["-faceSheet",order]); let show = app.buttons["Show Recovery Key"]; wait(show,"the key covered (\(order))")
            show.tap(); wait(app.buttons["Copy"],"the key after Face ID (\(order))",8); sleep(2)
            XCTAssert(app.buttons["Recovery Key"].exists && !show.exists,"the key went away after Face ID (\(order))"); keep("1shown-\(order)")
            copies("shown, \(order)"); keep("2copied-\(order)")
            app.buttons["Recovery Key"].tap(); wait(show,"covered again after a touch (\(order))",3); XCTAssertFalse(app.buttons["Copy"].exists,"Copy stays without the key")
        }
        open("full","list",["-icloud","new","-cloudOffered","NO","-faceSheet","first"]); wait(app.staticTexts["Your items on all your devices"],"the offer")
        press("Turn On"); wait(app.buttons["Copy"],"the new key"); copies("a new key"); keep("3new-copied")
        // After Change Recovery Key, with the app back seconds after each answer: the new key is shown and Copy reaches the clipboard.
        sky("unsaved","password",["-faceSheet","slow"]); let change = app.buttons["Change Recovery Key"]; reach(change); change.tap()
        wait(app.staticTexts["Change the Recovery Key?"],"the question about a new key",3); press("Change Key")
        wait(app.buttons["Recovery Key"],"the new key after Face ID",12); sleep(1); copies("a changed key, slow"); keep("4changed-copied")
    }
    // T-500 and T-501 through the cover window: a PIN, the Social Security number and the PIN of other identification are
    // shown after Face ID in every order of its sheet, and stay for their ten seconds.
    func testProtectedFaceSheet() {
        for order in ["first","late","slow","after"] {
            for (kind,cover,shown) in [("card","PIN, covered","PIN"),("socialSecurity","Social Security number, covered","Social Security number"),("otherID","PIN, covered","PIN")] {
                open("every","item",["-kind",kind,"-faceSheet",order]); let covered = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",cover)).firstMatch
                reach(covered); wait(covered,"\(kind): \(cover) (\(order))",5); covered.tap()
                let value = app.buttons[shown]; wait(value,"\(kind): shown after Face ID (\(order))",8); sleep(2)
                XCTAssert(value.exists && !covered.exists,"\(kind): went away after Face ID (\(order))"); keep("\(kind)-\(order)")
            }
        }
    }
    // T-92 and T-40: a wrong password can be repeated, and the right one connects.
    func testCloudTyped() {
        sky("typed","cloud"); wait(app.staticTexts["One more step"],"the question"); type("wrong"); keep("1typed"); press("Connect"); let problem = app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'not the Recovery Key'")).firstMatch; wait(problem,"what went wrong"); sleep(1); keep("2wrong")
        let box = app.textFields["Recovery Key"]; box.tap(); box.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:8)+Self.password); press("Connect"); wait(app.buttons["Add"],"the list"); XCTAssert(app.staticTexts["One more step"].waitForNonExistence(timeout:5)); sleep(1); keep("3connected")
    }
    // T-109 and T-105: each asks once, and the strong button is the safe one. T-535 and T-530: Remove asks Face ID (the
    // made-up device says yes) before the warning, this device has Rename and no Remove, and a new name is shown at once.
    func testCloudDevicesAndOff() {
        sky("on","settings"); let devices = line("Devices"); wait(devices,"Settings"); reach(devices); devices.tap(); wait(app.buttons["Remove iPad"],"the devices"); sleep(1); keep("1devices")
        XCTAssertFalse(app.buttons["Remove iPhone"].exists,"this device can be removed"); XCTAssert(text("To stop syncing this iPhone, turn iCloud off in Settings.").exists,"no word about this device")
        press("Rename iPhone"); let name = app.textFields["Name of this iPhone"]; wait(name,"the name field"); name.tap()
        name.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:8)+"Kitchen iPhone"); sleep(1); keep("1rename"); press("Save")
        wait(app.staticTexts["Kitchen iPhone"],"the new name"); XCTAssert(app.buttons["Rename Kitchen iPhone"].exists,"Rename is gone"); sleep(1); keep("1renamed")
        press("Remove iPad")
        question("Remove iPad?",["It was used 2 days ago.","If you still use it, keep it.","it erases its items, pictures, files and Access PIN","never reached your other devices"],"2remove"); press("Keep It"); XCTAssert(app.buttons["Remove iPad"].waitForExistence(timeout:3)); press("Remove iPad"); wait(app.staticTexts["Remove iPad?"],"the question again",3); press("Remove")
        XCTAssert(app.buttons["Remove iPad"].waitForNonExistence(timeout:5)); XCTAssert(app.buttons["Remove Mac"].exists); press("Done"); let off = line("Turn Off iCloud"); reach(off); off.tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH 'Turn iCloud off'")).firstMatch.waitForExistence(timeout:3)); sleep(1); keep("3off"); press("Leave It On"); off.tap(); sleep(1); press("Keep the iCloud Copy"); wait(app.buttons["Use iCloud"],"the way back on"); sleep(1); keep("4is-off")
    }
    // T-154: an item comes back from a daily backup and is open in the list.
    func testCloudCopies() {
        sky("on","settings"); let copies = line("Daily Backups"); wait(copies,"Settings"); reach(copies); XCTAssertEqual(copies.label,"Daily Backups"); copies.tap(); wait(app.staticTexts["Daily Backups"],"the backups"); sleep(1); keep("1copies")
        app.scrollViews.buttons.matching(NSPredicate(format:"label MATCHES '.* [0-9]{4}'")).firstMatch.tap(); let lost = line("Lakeside Library"); wait(lost,"what is gone"); sleep(1); keep("2items"); lost.tap()
        wait(app.buttons["Copy Number"],"its page"); wait(app.staticTexts["Lakeside Library"],"its name"); sleep(1); keep("3back")
    }
    // T-95 and T-97: where a picture is that is not here, and a change that did not get out.
    func testCloudWords() {
        sky("on","item"); let back = app.buttons["Back picture"]; wait(back,"the page"); reach(back); XCTAssertEqual(back.value as? String,"Not on this iPhone yet"); keep("1not-yet"); back.tap(); wait(text("Not on this iPhone yet"),"the same in the viewer"); keep("2viewer")
        sky("offline"); let note = line("Not sent to iCloud yet"); wait(note,"the note"); reach(note); sleep(1); keep("3offline")
    }
    // T-35: after another face was enrolled, the password opens it, typed on the lock screen.
    func testCloudNewFace() {
        sky("newFace"); wait(app.textFields["Recovery Key"],"the door"); sleep(1); keep("1door"); measure("door"); hides("the door",["Harbor","Northwind"]); type("wrong"); sleep(1); keep("2keyboard"); press("Open"); wait(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'not the Recovery Key'")).firstMatch,"what went wrong")
        leaveAndReturn(); type(Self.password); press("Open"); wait(row("Harbor Bank"),"the list"); sleep(1); keep("3open")
    }
    // The same door in the largest letters: everything in full size, reached by scrolling, also above the keyboard.
    func testCloudNewFaceLarge() {
        sky("newFace","list",big+["-look","dark"]); let box = app.textFields["Recovery Key"]; wait(box,"the door"); reach(box); sleep(1); keep("1door"); type(Self.password); sleep(1); keep("2keyboard"); app.typeText("\n"); wait(app.buttons["Settings"],"the list"); sleep(1); keep("3open")
        sky("typed","cloud",big+["-look","dark"]); wait(app.staticTexts["One more step"],"the question"); reach(box,4); sleep(1); keep("4field")
    }
    // T-400 and T-410: without the Recovery Key a quiet third choice asks first, Cancel changes nothing, and Start Over shows
    // the new Recovery Key. A device that was connected and left behind is asked for the new one and never offered this.
    func testCloudStartOver() {
        sky("typed","cloud",["-look","dark"]); wait(app.staticTexts["One more step"],"the question"); let link = app.buttons["Start Over in iCloud"]; reach(link,4); sleep(1); keep("1third-choice"); measure("the third choice")
        XCTAssert(app.buttons["Connect"].exists,"the main button is not Connect anymore")
        link.tap(); question("Start over in iCloud?",["set aside, not erased","old Recovery Key","new Recovery Key"],"2warning"); press("Cancel")
        XCTAssert(app.staticTexts["One more step"].waitForExistence(timeout:3),"Cancel left the page"); reach(link,4); link.tap(); wait(app.staticTexts["Start over in iCloud?"],"the warning again",3); press("Start Over")
        wait(app.staticTexts["Your Recovery Key"],"the new Recovery Key"); wait(app.buttons["Copy"],"Copy"); sleep(1); keep("3new-key")
        sky("behind","cloud",["-look","dark"]); wait(app.staticTexts["TouchSafe was started over"],"the device that was left behind"); XCTAssertFalse(app.buttons["Start Over in iCloud"].exists,"a connected device offers to start over"); sleep(1); keep("4behind"); measure("left behind")
    }
    // T-734: a typed key that was replaced asks before anything. Cancel changes nothing and empties the field, and Get My Items
    // says what came. A connected device beside another iCloud is asked for its key, and never offered to start over.
    func testCloudOldKey() {
        let old = "DEMQA-BCDEF-GHJKL-MNPQR-STUVW-XYZ22"
        sky("typed","cloud",["-look","dark"]); let box = app.textFields["Recovery Key"]; wait(box,"the field"); type(old); app.typeText("\n")
        question("A newer Recovery Key replaced this one",["does not open the files of 2 other devices","It will not connect","items you deleted since may come back"],"1question"); press("Cancel")
        wait(app.staticTexts["One more step"],"the page after Cancel"); XCTAssertNotEqual(box.value as? String,old,"the old key stays in the field")
        type(old); app.typeText("\n"); wait(app.buttons["Get My Items"],"the question again"); press("Get My Items")
        wait(app.staticTexts["Your items are here"],"what came"); sleep(1); keep("2came")
        // One touch connects, and another key can be typed all the same. The longest question and result, also in the largest letters.
        for (more,name) in [(["-look","dark"],"5"),(big,"6large-")] {
            sky("ready","cloud",more); let another = app.buttons["Type Another Recovery Key"]; reach(another,6); sleep(1); keep(name+"ready"); another.tap(); reach(box,6); keep(name+"field")
            XCTAssert(app.buttons["Use the Key from iCloud Keychain"].exists,"no way back"); type(old); app.typeText("\n"); wait(app.staticTexts["A newer Recovery Key replaced this one"],"the question"); sleep(1); keep(name+"question")
            reach(app.buttons["Go On Without Them"],8); keep(name+"question-end"); press("Go On Without Them"); wait(app.staticTexts["Your items are here"],"what came"); sleep(1); keep(name+"came")
        }
        for (name,title) in [("unproven","One more step"),("missing","One more step"),("foreign","iCloud has another Recovery Key")] {
            sky(name,"cloud"); wait(app.staticTexts[title],"the page \(name)"); sleep(1); keep("3\(name)"); XCTAssertEqual(app.buttons["Start Over in iCloud"].exists,name != "foreign","\(name): Start Over")
            sky(name,"cloud",big+["-look","dark"]); wait(app.staticTexts[title],"the page \(name), large"); reach(app.textFields["Recovery Key"],6); sleep(1); keep("4\(name)-large")
        }
    }
    // T-420 and T-430: the Recovery Key page has a quiet Change Recovery Key, which asks first, and Cancel changes nothing.
    // Change Key shows the new key, Not saved yet. T-461: before that the saved key is covered until Show Recovery Key.
    func testCloudChangeKey() {
        sky("on","password",["-look","dark"]); let change = app.buttons["Change Recovery Key"]; wait(change,"the quiet choice")
        let show = app.buttons["Show Recovery Key"]; wait(show,"the key covered"); XCTAssertFalse(app.buttons["Copy"].exists,"the key is shown without Face ID")
        show.tap(); wait(app.buttons["Copy"],"the key after Face ID"); reach(change,4); sleep(1); keep("1choice"); measure("the page")
        XCTAssert(app.buttons["Done"].exists,"the main button is not Done anymore")
        change.tap(); question("Change the Recovery Key?",["stops working at once","off for a long time","save it before you close"],"2warning"); press("Cancel")
        XCTAssert(app.buttons["Done"].waitForExistence(timeout:3),"Cancel changed something"); reach(change,4); change.tap(); wait(app.staticTexts["Change the Recovery Key?"],"the warning again",3); press("Change Key")
        wait(app.buttons["Saved"],"Not saved yet"); wait(app.buttons["Copy"],"the new key"); sleep(1); keep("3new-key")
    }
    // T-445 T-442: turning iCloud off offers Keep and Delete; Delete lists the devices that still use iCloud and stays
    // unavailable until none does, Remove asks as always, and Delete erases and says how much.
    func testCloudDelete() {
        sky("on","settings",["-look","dark"]); let off = line("Turn Off iCloud"); wait(off,"Settings"); reach(off); off.tap()
        question("Turn iCloud off on this iPhone?",["Keep the iCloud copy","delete it"],"1choices")
        for each in ["Keep the iCloud Copy","Delete the iCloud Copy","Leave It On"] { XCTAssert(app.buttons[each].exists,"no \(each)") }
        press("Delete the iCloud Copy"); wait(app.staticTexts["Delete the iCloud copy?"],"the warning"); wait(app.buttons["Remove iPad"],"the devices that still use iCloud"); sleep(1); keep("2still-used"); measure("still used")
        XCTAssertFalse(app.buttons["Delete"].isEnabled,"Delete while another device uses iCloud")
        let remove = app.buttons["Remove iPad"]; reach(remove); remove.tap(); question("Remove iPad?",["If you still use it, keep it."],"3remove"); press("Remove"); XCTAssert(remove.waitForNonExistence(timeout:5))
        let mac = app.buttons["Remove Mac"]; reach(mac); mac.tap(); wait(app.staticTexts["Remove Mac?"],"the question",3); press("Remove"); XCTAssert(mac.waitForNonExistence(timeout:5))
        let delete = app.buttons["Delete"]; wait(app.staticTexts["No other device uses iCloud now."],"the way is free"); sleep(1); keep("4warning"); measure("the warning")
        XCTAssert(delete.isEnabled,"Delete stays unavailable"); press("Delete"); wait(app.staticTexts["The iCloud copy is deleted"],"what was erased"); sleep(1); keep("5erased")
        press("Done"); wait(app.buttons["Use iCloud"],"iCloud is off"); sleep(1); keep("6off")
    }
    func testCloudScreens() { walkCloud() }
    func testCloudScreensLarge() { walkCloud(big+["-look","dark"]) }
}

extension Pad {
    func testPadCloud() {
        walkCloud()
        sky("newFace"); type(Self.password); press("Open"); wait(row("Harbor Bank"),"the list")
        sky("on","settings"); let devices = line("Devices"); wait(devices,"Settings"); reach(devices,above:app.buttons["Done"]); devices.tap(); wait(app.buttons["Remove Mac"],"the devices"); press("Remove Mac"); wait(app.staticTexts["Remove Mac?"],"the question"); sleep(1); keep("question"); press("Keep It")
    }
}
