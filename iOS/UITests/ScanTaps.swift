import notify
import XCTest

// The camera screen, with drawn pictures in place of a camera. The same on the iPhone and the iPad:
//   bash iOS/sim.sh test [pad] testGuidedScan
extension Hands {
    var title: XCUIElement { app.staticTexts["scan title"] }
    var hint: XCUIElement { app.staticTexts["scan hint"] }
    func scan(_ scene: String = "usual",_ more: [String] = []) { open("full","scan",["-camera","YES","-quiet","YES","-scene",scene]+more) }
    func until(_ element: XCUIElement,_ words: String,_ seconds: TimeInterval = 25) {
        let there = expectation(for:NSPredicate(format:"label BEGINSWITH %@",words),evaluatedWith:element)
        if XCTWaiter().wait(for:[there],timeout:seconds) != .completed { keep("not-"+words.prefix(12)); XCTFail("never: \(words). It says \(element.exists ? element.label : "nothing")") }
    }
    // The side that a picture in the form has.
    func sides() -> [String] { app.buttons.matching(identifier:"form picture").allElementsBoundByIndex.map { $0.label.replacingOccurrences(of:" picture",with:"") } }

    // Front, turn over, back, and both are in the form with their sides. Three touches from the form and back.
    func guidedScan() {
        open("full","add",["-camera","YES","-quiet","YES"]); let start = app.buttons["Scan Front and Back"]; wait(start,"the button in the form"); sleep(1); keep("0form"); start.tap()
        until(title,"Front of the card"); XCTAssert(app.staticTexts["Side 1 of 2"].exists || spoken().contains("Side 1 of 2"),"which side"); keep("1front"); measure("front")
        XCTAssertFalse(app.buttons["Skip Back"].exists)
        wait(app.buttons["Use This"],"the front by itself",40); sleep(1); keep("2front-taken"); measure("taken"); press("Use This")
        until(title,"Now turn it over"); XCTAssert(spoken().contains("Side 2 of 2")); keep("3turn"); measure("turn")
        until(title,"Back of the card"); wait(app.buttons["Use This"],"the back by itself",40); sleep(1); keep("4back-taken"); press("Use This")
        wait(tile("Front"),"the form"); sleep(3); reach(tile("Back")); keep("5form")
        XCTAssertFalse(app.buttons["Scan Front and Back"].exists || app.buttons["Scan the Back"].exists,"asked for more"); XCTAssertEqual(Set(sides()),["Front","Back"])
    }
    // The whole way: both sides from the camera, read by themselves, compared, saved, and the real pictures on the page.
    func scanToSave(_ kind: String = "card",_ shown: [(String,String)] = [("Number","4 0 0 0, 0 5 6 6, 5 5 6 6, 5 5 5 6"),("Expiration","09/29"),("Name on card","ALEX MORGAN")]) {
        open("empty","scan",["-camera","YES","-scene","read","-kind",kind]); wait(app.buttons["Use This"],"\(kind): the first side",60); sleep(2); keep("\(kind)-1taken"); press("Use This")
        if kind != "passport" { until(title,"Now turn it over"); wait(app.buttons["Use This"],"\(kind): the back",60); sleep(2); keep("\(kind)-2back"); press("Use This") }
        wait(app.staticTexts["Is this right?"],"\(kind): the question by itself",150); sleep(2); keep("\(kind)-3check"); measure("\(kind): the check")
        for (name,value) in shown { let line = app.descendants(matching:.any)["\(name), check this"].firstMatch; XCTAssert(line.exists && line.value as? String == value,"\(kind), \(name): \(line.exists ? line.value ?? "" : "missing")") }
        for _ in 0..<8 where !app.buttons["Yes, Save"].exists { press("More"); sleep(2) }
        press("Yes, Save"); wait(app.buttons["Edit"],"\(kind): its page",8); sleep(3); keep("\(kind)-4page")
        XCTAssert(app.buttons[kind == "passport" ? "Photo page picture" : "Front picture"].exists && app.buttons["Back picture"].exists == (kind != "passport"),"\(kind): its pictures: \(app.buttons.allElementsBoundByIndex.map(\.label))")
    }
    func scanAgain() {
        scan(); wait(app.buttons["Use This"],"the front",40); press("Take Again"); until(title,"Front of the card"); wait(app.buttons["Use This"],"the front again",40); press("Use This")
        until(title,"Now turn it over"); press("Skip Back"); wait(app.buttons["Scan the Back"],"the form without a back"); sleep(3); XCTAssertEqual(sides(),["Front"])
        act("Front","Retake Front"); until(title,"Front of the card"); XCTAssertFalse(spoken().contains("Side 1 of")); wait(app.buttons["Use This"],"the front once more",40); press("Use This")
        wait(app.buttons["Scan the Back"],"the form"); sleep(3); XCTAssertEqual(sides(),["Front"]); reach(app.buttons["Scan the Back"]); press("Scan the Back"); until(title,"Back of the card")
        wait(app.buttons["Use This"],"only the back",40); press("Use This"); wait(tile("Back"),"the form"); sleep(3); XCTAssertEqual(Set(sides()),["Front","Back"])
        act("Front","Retake Front"); until(title,"Front of the card"); press("Cancel"); wait(tile("Front"),"the form after Cancel"); XCTAssertEqual(Set(sides()),["Front","Back"])
    }
    // A lock in the middle: the picture that nobody has said yes to is gone, the one before it is not.
    func scanLock() throws {
        scan(); wait(app.buttons["Use This"],"the front",40); press("Use This"); until(title,"Back of the card",40); wait(app.buttons["Use This"],"the back",40)
        leaveAndReturn(); wait(app.buttons["Scan the Back"],"the form after the lock"); sleep(2); keep("1after-lock"); XCTAssertEqual(sides(),["Front"]); XCTAssertFalse(app.buttons["Use This"].exists)
        press("Scan the Back"); until(title,"Back of the card"); switcher(); keep("2switcher"); let seen = try read()
        XCTAssert(seen.contains("TouchSafe"),"the app is not in the picture: \(seen)"); XCTAssertFalse(seen.contains("Backofthecard") || seen.contains("Questions"),"the app switcher shows the camera")
        app.activate(); wait(app.buttons["Scan the Back"],"the form")
    }
    // By hand, when no edges can be found: nothing is lost.
    func scanByHand() {
        scan("unclear"); until(title,"Front of the card"); until(hint,"Not found yet"); keep("1not-found"); press("Take Picture")
        wait(app.buttons["Use Picture"],"the cutting screen",30); sleep(2); keep("2cut"); press("Cancel"); until(title,"Front of the card"); press("Take Picture")
        wait(app.buttons["Use Picture"],"the cutting screen again",30); sleep(1); press("Use Picture"); until(title,"Now turn it over",30); press("Skip Back")
        wait(app.buttons["Scan the Back"],"the form"); sleep(1); XCTAssertEqual(sides(),["Front"])
    }
    func scanHints() {
        for (scene,words) in [("far","Move closer"),("close","Move farther"),("partly","Show the whole"),("leaning","Hold the"),("two","Only one"),("glare","Too much glare"),("dark","It is too dark"),("empty","Not found yet")] {
            scan(scene); until(hint,words); sleep(1); keep(scene); XCTAssertFalse(app.buttons["Use This"].exists,"\(scene): taken by itself"); if scene == "far" { measure(scene) }
            if scene == "dark" { press("Light"); wait(app.buttons["Use This"],"the picture with the light on",40); XCTAssert(spoken().contains("Front of the card")) }
        }
        scan("plain"); wait(app.buttons["Use This"],"a white card on a light table",40); sleep(1); keep("plain")
        scan("same"); wait(app.buttons["Use This"],"the front",40); press("Use This"); until(title,"Now turn it over"); sleep(8); XCTAssertEqual(title.label,"Now turn it over"); XCTAssertFalse(app.buttons["Use This"].exists,"the front was taken twice")
    }
    func scanTrouble() {
        for (scene,words,button) in [("refused","The camera is off for TouchSafe","Open Settings"),("missing","There is no camera to use",""),("inUse","Another app uses the camera",""),("beside","The camera needs the whole screen",""),("stopped","The camera stopped","Try Again")] {
            scan(scene); until(title,words); sleep(1); keep(scene); measure(scene); wait(app.buttons["Choose from Photos"],"\(scene): Photos",2); wait(app.buttons["Choose a File"],"\(scene): File",2)
            if !button.isEmpty { wait(app.buttons[button],"\(scene): \(button)",2) }
            press("Cancel"); wait(app.buttons["Scan Front and Back"],"\(scene): the form")
        }
        scan("refused"); until(title,"The camera is off"); press("Choose from Photos")
        for _ in 0..<5 where !app.buttons["Use Picture"].exists { sleep(3); app.coordinate(withNormalizedOffset:CGVector(dx:0.16,dy:0.45)).tap(); _ = app.buttons["Use Picture"].waitForExistence(timeout:6) }
        wait(app.buttons["Use Picture"],"a picture from Photos",12); press("Use Picture"); wait(app.buttons["Skip Back"],"the back",20); press("Skip Back"); wait(app.buttons["Scan the Back"],"the form"); XCTAssertEqual(sides(),["Front"])
    }
    // Each picture has to be looked at.
    func scanLooks(_ more: [String],_ name: String) {
        scan("usual",more); until(title,"Front of the card"); sleep(1); keep(name+"-1front"); measure(name)
        wait(app.buttons["Use This"],"the front",40); sleep(1); keep(name+"-2taken"); measure(name+" taken"); press("Use This"); until(title,"Now turn it over"); sleep(1); keep(name+"-3turn"); measure(name+" turn")
        scan("leaning",more); until(hint,"Hold the"); keep(name+"-4hint"); scan("empty",more); until(hint,"Not found yet"); keep(name+"-5search")
        scan("refused",more); until(title,"The camera is off"); sleep(1); keep(name+"-6refused"); measure(name+" refused")
    }
}
// The frame follows the document, and turns by hand. Pages one after the other become one file.
extension Hands {
    var turnFrame: XCUIElement { app.buttons["turn frame"] }
    func frameIs(_ way: String,_ what: String,_ seconds: TimeInterval = 20) {
        let there = expectation(for:NSPredicate(format:"value == %@",way),evaluatedWith:turnFrame)
        if XCTWaiter().wait(for:[there],timeout:seconds) != .completed { XCTFail("\(what): the frame is \(turnFrame.exists ? turnFrame.value as? String ?? "" : "missing"), not \(way)") }
    }
    // A card printed standing: the frame stands up by itself, the picture is cut standing, and the back keeps the way.
    func scanStanding() {
        scan("upright"); until(title,"Front of the card"); frameIs("Upright","the front"); sleep(1); keep("1standing-front"); measure("standing")
        wait(app.buttons["Use This"],"the front by itself",40); sleep(1); keep("2standing-taken"); press("Use This")
        until(title,"Back of the card",30); XCTAssertEqual(turnFrame.value as? String,"Upright","the back lies again")
        wait(app.buttons["Use This"],"the back by itself",40); sleep(1); keep("3standing-back"); press("Use This")
        wait(tile("Front"),"the form"); sleep(3); reach(tile("Back")); keep("4standing-form"); XCTAssertEqual(Set(sides()),["Front","Back"])
        // By hand, with nothing in view: the frame turns and stays.
        scan("empty"); until(title,"Front of the card"); frameIs("Sideways","a card at first")
        press("Turn Frame"); frameIs("Upright","turned by hand",3); sleep(4); keep("5turned-by-hand"); XCTAssertEqual(turnFrame.value as? String,"Upright","it turned back by itself")
        press("Turn Frame"); frameIs("Sideways","turned back by hand",3)
    }
    // Three pages of a letter, each asked for by number, and Done makes one PDF file of them in the form, saved with the item.
    func scanPages() {
        let note = ["-kind","note"]
        scan("usual",note); until(title,"Page 1"); frameIs("Upright","a page"); XCTAssertFalse(app.staticTexts["pages taken"].exists)
        wait(app.buttons["Add Page"],"page 1 by itself",40); sleep(1); keep("1page1"); measure("page 1"); XCTAssertFalse(app.buttons["Use This"].exists); press("Add Page")
        until(title,"Page 2"); XCTAssertEqual(app.staticTexts["pages taken"].label,"1 page taken"); XCTAssertFalse(app.buttons.matching(identifier:"Cancel").allElementsBoundByIndex.contains { $0.isHittable },"Cancel throws away a page")
        sleep(1); keep("2page2-aiming"); measure("page 2 aiming")
        wait(app.buttons["Add Page"],"page 2 by itself",40); press("Add Page"); until(title,"Page 3"); XCTAssertEqual(app.staticTexts["pages taken"].label,"2 pages taken")
        wait(app.buttons["Add Page"],"page 3 by itself",40); sleep(1); keep("3page3"); press("Done")
        let file = app.buttons.matching(identifier:"form file").firstMatch
        wait(file,"the file in the form",20); reach(file); sleep(1); keep("4form")
        XCTAssert(file.label.hasPrefix("File Scan ") && file.label.hasSuffix(".pdf"),"the file: \(file.label)")
        XCTAssert((file.value as? String)?.hasPrefix("PDF, ") == true && (file.value as? String)?.hasSuffix("New") == true,"\(String(describing:file.value))")
        press("Save")
        let saved = app.buttons.matching(identifier:"page file").firstMatch
        wait(saved,"the file on the page",20); reach(saved); sleep(1); keep("5page")
        XCTAssert(saved.label.hasPrefix("File Scan ") && saved.label.hasSuffix(".pdf"),"on the page: \(saved.label)")
    }
    // Pictures of the camera at work, with nothing taken by itself: a card that stands, a page that lies, dark, and the largest text.
    func scanPictures() {
        let hand = ["-byHand","YES"], note = ["-kind","note"]
        scan("upright",hand); until(title,"Front of the card"); frameIs("Upright","a card that stands"); sleep(2); keep("1card-standing"); measure("card standing")
        scan("wide",hand+note+["-look","dark"]); until(title,"Page 1"); frameIs("Sideways","a page that lies"); sleep(2); keep("2page-lying-dark"); measure("page lying")
        scan("usual",hand+note); until(title,"Page 1"); frameIs("Upright","a page"); sleep(3); press("Take Picture"); wait(app.buttons["Add Page"],"page 1",30); press("Add Page")
        until(title,"Page 2"); sleep(5); keep("3page2-count"); press("Take Picture"); wait(app.buttons["Add Page"],"page 2",30); keep("4page2-taken")
        scan("upright",hand+big); until(title,"Front of the card"); frameIs("Upright","the largest text"); sleep(2); press("Take Picture"); wait(app.buttons["Use This"],"the front",30); press("Use This")
        until(title,"Back of the card",30); sleep(4); keep("5back-largest"); measure("back, largest text")
    }
    // A page printed lying turns the frame sideways; paper whose edges cannot be seen is taken as it lies in the frame.
    func scanPaperWays() {
        scan("wide",["-kind","note"]); until(title,"Page 1"); frameIs("Sideways","a page that lies"); sleep(1); keep("1wide"); measure("wide")
        wait(app.buttons["Add Page"],"the lying page by itself",40); sleep(1); keep("2wide-taken")
        scan("unclear",["-kind","note"]); until(title,"Page 1"); until(hint,"Not found yet"); press("Take Picture")
        wait(app.buttons["Add Page"],"the whole frame",30); until(hint,"No edges were found"); sleep(1); keep("3whole-frame"); press("Done")
        wait(app.buttons.matching(identifier:"form file").firstMatch,"the file of one page",20)
    }
}
// T-34: the cover over everything, as soon as the screen is recorded, and what was open after it.
extension Hands {
    func record(_ now: Bool) { notify_post("com.rapidcrush.touchsafe.demo.recording."+(now ? "on" : "off")) }
    func recording() throws {
        let words = app.staticTexts["This screen is being recorded or shown elsewhere"]
        // Words in view on each screen. On the iPad the version line of the settings sheet lies below Done, out of view.
        let screens: [(scenario: String,screen: String,more: [String],there: String,secrets: [String])] = [
            ("full","list",[],"Settings",["Harbor","4821","Searchyouritems"]),("full","shown",[],"Number",["Harbor","4539","407","4821"]),("full","photo",[],"Close",["Harbor","4539"]),
            ("full","filled",["-quiet","YES"],"Save",["Northwind","03/29","Details"]),("full","edit",[],"Save",["Harbor","Details"]),("full","cut",[],"Use Picture",["Harbor","4539"]),("full","settings",[],"Done",["Version","Backup","Export"]),
            ("full","word",["-toldSharing","NO"],"Share",["leavesTouchSafe","Thepicture"]),("empty","scan",["-camera","YES","-quiet","YES","-scene","same"],"Use This",["Harbor","4539","Frontofthecard"]),("empty","check",[],"Yes, Save",["40000566","09/29","Isthisright"])]
        for one in screens {
            open(one.scenario,one.screen,one.more); wait(app.buttons[one.there].firstMatch,"\(one.screen): \(one.there)",one.screen == "check" ? 150 : 40); sleep(1)
            let before = try read(); XCTAssert(one.secrets.contains { before.contains($0) },"\(one.screen): the reader sees nothing: \(before)")
            record(true); wait(words,"\(one.screen): why it is covered",4); usleep(600_000); keep("\(one.screen)-covered")
            let seen = try read(); for secret in one.secrets { XCTAssertFalse(seen.contains(secret),"\(one.screen): \(secret) can be seen in the recording") }
            XCTAssertFalse(app.buttons[one.there].firstMatch.isHittable,"\(one.screen): can still be touched"); hides("\(one.screen), recorded",["4539000012344821","4000056655665556"])
            record(false); XCTAssert(words.waitForNonExistence(timeout:4),"\(one.screen): the cover stays")
            // Values that were compared are put away, as after every look away. Everything else is where it was.
            wait(app.buttons[one.screen == "check" ? "Save" : one.screen == "shown" ? "Number, covered" : one.there].firstMatch,"\(one.screen): afterwards",5)
        }
        open("locked"); wait(app.buttons["Unlock"].firstMatch,"the lock screen"); record(true); sleep(1); XCTAssert(app.buttons["Unlock"].firstMatch.exists && !words.exists,"the lock screen is gone"); record(false)
        for more in [big,["-look","dark"]] { open("full","list",more); wait(row("Harbor Bank"),"the list"); record(true); wait(words,"why",4); sleep(1); keep("words\(more[0] == "-look" ? "-dark" : "-large")"); record(false) }
    }
}
extension Taps {
    func testRecording() throws { try recording() }
    func testGuidedScan() { guidedScan() }
    func testScanToSave() { scanToSave() }
    func testScanDocuments() { scanToSave("passport",[]); scanToSave("license",[]) }
    func testScanAgain() { scanAgain() }
    func testScanLock() throws { try scanLock() }
    func testScanByHand() { scanByHand() }
    func testScanHints() { scanHints() }
    func testScanTrouble() { scanTrouble() }
    func testScanDark() { scanLooks(["-look","dark"],"dark") }
    func testScanLargeText() { scanLooks(big,"large"); scanLooks(big+["-look","dark"],"large-dark") }
    func testScanStanding() { scanStanding() }
    func testScanPages() { scanPages() }
    func testScanPaperWays() { scanPaperWays() }
    func testScanPictures() { scanPictures() }
}
extension Pad {
    func testRecording() throws { try recording() }
    func testPadScanPages() { scanPages() }
    func testGuidedScan() { guidedScan() }
    func testScanToSave() { scanToSave() }
    func testScanAgain() { scanAgain() }
    func testScanLock() throws { try scanLock() }
    func testScanLargeText() { scanLooks(big,"large") }
    func testScanTurned() {
        for (name,way) in [("left",UIDeviceOrientation.landscapeLeft),("down",.portraitUpsideDown),("right",.landscapeRight),("upright",.portrait)] { turn(way); scanLooks(name == "right" ? ["-look","dark"] : [],name) }
        // Turned while the camera is on.
        scan("empty"); until(title,"Front of the card"); turn(.landscapeLeft); sleep(1); keep("turning-1"); measure("turned to the side"); turn(.portrait); sleep(1); keep("turning-2"); measure("turned back")
    }
}
