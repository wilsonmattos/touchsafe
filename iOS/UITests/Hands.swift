import UIKit
import Vision
import XCTest

// What both devices share: opening a screen, touching, reading the screen and keeping pictures.
class Hands: XCTestCase {
    let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier:"com.apple.springboard")
    let number = "4539000012344821", big = ["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
    override func setUp() { continueAfterFailure = true; answerSystem() }
    // A question of the system lies over the app, and then the app is covered. Says no to each.
    func answerSystem() {
        for _ in 0..<3 where home.alerts.firstMatch.exists {
            let no = home.alerts.buttons.matching(NSPredicate(format:"label BEGINSWITH %@ OR label == %@","Don","Cancel")).firstMatch
            (no.exists ? no : home.alerts.buttons.firstMatch).tap(); sleep(1)
        }
    }
    func open(_ scenario: String = "full",_ screen: String = "list",_ more: [String] = []) {
        app.launchArguments = ["-demo",scenario,"-screen",screen]+more
        app.launch()
    }
    func keep(_ name: String) { let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    func note(_ text: String) { print("NOTE \(name) \(text)") }
    func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",title+",")).firstMatch }
    func field(_ title: String) -> XCUIElement { let f = app.textFields[title]; return f.exists ? f : app.textViews[title] }
    // The one that can be reached: the page behind a sheet may have the same button.
    // While a question is open only its own buttons count: a picture behind it is called Back as well, and lies just under that button.
    func press(_ title: String) {
        let question = app.alerts.firstMatch
        let all = (question.exists ? question.buttons : app.buttons).matching(NSPredicate(format:"label == %@",title)).allElementsBoundByIndex
        let screen = app.windows.firstMatch.frame
        // Over a question the tool sometimes calls a button unreachable that is in plain view. The touch is real either way, and what follows shows whether it worked.
        guard let b = all.last(where:{ $0.isHittable }) ?? all.last(where:{ $0.exists && screen.contains($0.frame) }) else { XCTFail("no button to press: \(title)"); return }
        // By position: a question over the page counts as an alert, and tap() would answer it with Cancel first.
        b.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
    }
    func wait(_ e: XCUIElement,_ what: String,_ seconds: TimeInterval = 10) { XCTAssert(e.waitForExistence(timeout:seconds),"not there: \(what)") }
    // Above the bottom bar, too: iOS calls what is behind it reachable. On the iPad a sheet ends far above the screen,
    // and a touch below its bar lands beside it and closes it: there `above` is the bar's button.
    func reach(_ e: XCUIElement,_ most: Int = 20,above bar: XCUIElement? = nil) {
        let end = bar.flatMap { $0.exists ? $0.frame.minY-8 : nil } ?? app.windows.firstMatch.frame.maxY-150
        for _ in 0..<most where !e.exists || !e.isHittable || e.frame.maxY > end { app.swipeUp(velocity:.slow) }
    }
    // A picture in the form, and one of the things that can be done with it.
    func tile(_ side: String) -> XCUIElement { app.buttons.matching(identifier:"form picture").matching(NSPredicate(format:"label == %@",side+" picture")).firstMatch }
    func act(_ side: String,_ action: String) {
        let picture = tile(side); reach(picture); picture.tap(); wait(app.buttons[action],"\(action) for the \(side.lowercased())",3); press(action)
    }
    // A new vault offers the Access PIN once. These tests are about something else.
    func passPinOffer() { if app.buttons["Not Now"].waitForExistence(timeout:5) { press("Not Now") } }
    // The empty list has one Add. The question what it is comes after it.
    var emptyList: XCUIElement { app.staticTexts["Nothing here yet"] }
    func addFromEmpty(_ pick: String = "Payment card") { press("Add"); wait(app.staticTexts["What do you want to add?"],"the question",3); press(pick) }
    func leaveAndReturn() { XCUIDevice.shared.press(.home); sleep(1); app.activate() }
    // Everything that VoiceOver could read, in one text.
    func spoken() -> String { app.debugDescription.replacingOccurrences(of:"0x[0-9a-f]+",with:"",options:.regularExpression) }
    // Without the place and size of each element: they are numbers too, and a button that stood 1407 points down once
    // read as the code 407. What is read stays whole, so nothing a person could see or hear is left out.
    func hides(_ when: String,_ secrets: [String]) {
        let all = spoken().replacingOccurrences(of:#"\{\{[-0-9.e, ]+\}, \{[-0-9.e, ]+\}\}"#,with:" ",options:.regularExpression)
        let plain = all.filter { !$0.isWhitespace && $0 != "," }
        for secret in secrets where plain.contains(secret) {
            // Where it stands, so the cause is found without running it again. Only made-up numbers are in these tests.
            let lines = all.split(separator:"\n").filter { $0.filter { !$0.isWhitespace && $0 != "," }.contains(secret) }
            XCTFail("\(when): \(secret) can be read in: \(lines.prefix(3).joined(separator:" | "))")
        }
    }
    // What an eye reads on the screen, also in the pictures of the app switcher. Without spaces: the reader loses some.
    // Once as a whole and then each quarter by itself, or it passes over small words beside large ones.
    func read() throws -> String {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage), w = image.width, h = image.height
        let quarters = [(0,0),(1,0),(0,1),(1,1)].map { CGRect(x:$0*w/2,y:$1*h/2,width:w/2,height:h/2) }
        // In the simulator the accurate reader sometimes finds nothing at all where the quick one reads plain words,
        // such as the large letters of a picture in the viewer. A reader that sees nothing would pass every "cannot be seen", so the
        // quick one looks again wherever the accurate one found nothing.
        func words(_ part: CGImage,_ level: VNRequestTextRecognitionLevel) throws -> [String] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = level
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.004       // the app switcher of an iPad makes everything small
            try VNImageRequestHandler(cgImage:part).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }
        return try ([image]+quarters.compactMap { image.cropping(to:$0) }).map { part in
            let seen = try words(part,.accurate)
            return (seen.isEmpty ? try words(part,.fast) : seen).joined(separator:"\n")
        }.joined(separator:"\n").replacingOccurrences(of:" ",with:"")
    }
    // On the iPad straight from the app: there the Home Screen shows its Dock instead.
    func switcher() {
        if app.windows.firstMatch.frame.width < 600 { XCUIDevice.shared.press(.home); sleep(1) }
        home.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.999))
            .press(forDuration:0.1,thenDragTo:home.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)),withVelocity:300,thenHoldForDuration:1)
        sleep(1)
    }
    // What was copied, pasted into the notes of the open card as a person would. Only the app in front may read it.
    func pasted() -> String {
        app.buttons["Edit"].tap(); wait(app.buttons["Cancel"],"the form"); sleep(1)
        let notes = field("Notes"); reach(notes); notes.tap(); sleep(1)
        let before = notes.value as? String ?? ""
        let paste = app.menuItems["Paste"]
        notes.press(forDuration:1.2); if !paste.waitForExistence(timeout:3) { notes.tap() }
        wait(paste,"Paste in the menu",3); paste.tap(); sleep(1)
        let after = notes.value as? String ?? "", start = after.commonPrefix(with:before)
        // iOS sets a space between the pasted word and the next one. Spaces inside it stay and fail the test.
        return String(after.dropFirst(start.count).prefix(max(0,after.count-before.count))).trimmingCharacters(in:.whitespaces)
    }
    func putPicture() throws {
        let size = CGSize(width:1200,height:800)
        let image = UIGraphicsImageRenderer(size:size).image { c in
            UIColor(white:0.8,alpha:1).setFill(); c.fill(CGRect(origin:.zero,size:size))
            ("DEMO CARD" as NSString).draw(at:CGPoint(x:200,y:300),withAttributes:[.font:UIFont.boldSystemFont(ofSize:140)])
        }
        UIPasteboard.general.setData(try XCTUnwrap(image.pngData()),forPasteboardType:"public.png")
    }
    // Every button that can be reached now: large enough, and inside the screen.
    func measure(_ what: String) {
        let screen = app.windows.firstMatch.frame
        var count = 0
        for b in app.buttons.allElementsBoundByIndex where b.exists && b.isHittable {
            let f = b.frame; count += 1
            XCTAssert(f.width >= 51.5 && f.height >= 51.5,"\(what): \(b.label) is \(f.size)")
            XCTAssert(f.minX >= -1 && f.maxX <= screen.maxX+1,"\(what): \(b.label) reaches out of the screen: \(f)")
        }
        XCTAssertGreaterThan(count,0,"\(what): no buttons to measure"); note("\(what): \(count) buttons")
    }
    // Where a page scrolls. On the iPad the middle of the screen lies beside the list, so the list itself is touched.
    func up(_ what: String) { (what.hasSuffix("list") && app.scrollViews.firstMatch.exists ? app.scrollViews.firstMatch : app).swipeUp(velocity:.slow); usleep(600_000) }
    // A whole page, from top to bottom.
    func walk(_ what: String) {
        sleep(2); measure(what); keep(what+"-1")
        for i in 2...12 {
            let before = spoken(); up(what)
            if spoken() == before { return }
            measure(what); if i < 8 { keep("\(what)-\(i)") }
        }
    }
    // T-66: what was read from two pictures is marked, compared on one page, and saved with two touches.
    func readFields() throws {
        let read = "4000056655665556", check = app.staticTexts["Is this right?"]
        func scanned(_ count: Int = 6) { open("empty","scanned"); wait(app.buttons["Check \(count) Values"],"what was read",150) }
        scanned(); sleep(1); keep("1form"); measure("the form"); hides("in the form",[read,"407"])
        // The second touch of a trembling hand lands where the next button is. It must not answer.
        let save = app.buttons["Save"].firstMatch; save.doubleTap(); wait(check,"the page that compares",3); usleep(300_000); XCTAssert(check.exists && !app.buttons["Copy Number"].exists,"a double touch confirmed it unseen")
        sleep(2); keep("2check"); measure("the check")
        for (name,value) in [("Card","Harbor Bank"),("Number","4 0 0 0, 0 5 6 6, 5 5 6 6, 5 5 5 6"),("Expiration","09/29"),("Name on card","ALEX MORGAN"),("Issuer phone","800 555 0142"),("Security code","4 0 7")] {
            let line = app.descendants(matching:.any)["\(name), check this"].firstMatch; XCTAssert(line.exists && line.value as? String == value,"\(name): \(line.exists ? line.value ?? "" : "missing")")
        }
        let seen = try self.read(); XCTAssert(seen.contains("40000566"),"the number cannot be seen to compare it")
        for _ in 0..<4 where !app.buttons["Yes, Save"].exists { press("More"); sleep(1) }      // six values are more than one page
        XCTAssert(app.buttons["Yes, Save"].exists,"the last line cannot be reached")
        press("Yes, Save"); wait(app.buttons["Copy Number"],"the saved card",5); sleep(1); keep("3saved"); XCTAssert(app.staticTexts["Harbor Bank"].firstMatch.exists); hides("saved",[read])
        // With the code, and one value that has to be changed.
        scanned(); press("Save"); wait(check,"the page that compares",3); sleep(1); keep("4code")
        press("Change Expiration"); let date = app.textFields.matching(NSPredicate(format:"label BEGINSWITH 'Expiration'")).firstMatch; wait(date,"the field",3); sleep(1); keep("5change")
        for _ in 0..<8 where !["","MM/YY"].contains(date.value as? String ?? "") { date.typeText(XCUIKeyboardKey.delete.rawValue) }      // until it is empty, as a person would
        date.typeText("1030"); press("Done"); wait(app.buttons["Save"],"Save",3)
        reach(app.staticTexts["Details"]); XCTAssert(app.buttons["Number, covered, check this"].exists,"the mark is not said"); XCTAssertEqual(field("Expiration").value as? String,"10/30","changed, and still marked"); hides("after the change",[read,"407"]); keep("6rest")
        // The page shows a number, so it is gone after a look away.
        press("Save"); wait(check,"the rest",3); XCTAssertFalse(app.descendants(matching:.any)["Expiration, check this"].exists,"asked twice"); leaveAndReturn(); wait(app.buttons["Save"],"the form after the lock"); sleep(1); XCTAssertFalse(check.exists,"the numbers are in view after the lock"); keep("7after-lock")
        press("Save"); wait(check,"the check after the lock",3); sleep(1); press("Yes, Save"); wait(app.buttons["Copy Number"],"the saved card",5); XCTAssertEqual(app.buttons["Copy Expiration"].value as? String,"10/30")
        for look in ["light","dark"] { open("empty","scanned",["-look",look]); wait(app.buttons["Check 6 Values"],"what was read",150); reach(field("Expiration, check this"),6); sleep(1); keep("8marks-\(look)"); measure("the marks, \(look)") }
    }
    // T-45: each kind from the question what it is to its page, found by the search and changed again.
    func everyKind() {
        let kinds: [(pick: String,form: String,field: String,text: String,found: String,change: String,more: String)] = [
            ("Driver\u{2019}s license","Add a Driver's License","Title","Demo License","Demo License","State","Florida"),("Passport","Add a Passport","Title","Demo Passport","Demo Passport","Country","Utopia"),
            ("Insurance card","Add an Insurance Card","Insurer","Cedar Mutual","Cedar Mutual","Plan","Family"),("Membership card","Add a Membership Card","Organization","Seaside Library","Seaside Library","Phone","8005550155"),("Notes & files","Add Notes & Files","Notes","Second dock on the left","Notes & Files","Title","Boat Slip"),
            ("Bank account","Add a Bank Account","Bank","Demo Bank","Demo Bank","Account type","Checking"),("Vehicle","Add a Vehicle","Title","Demo Car","Demo Car","Plate","KTW 482"),
            ("Social Security card","Add a Social Security Card","Title","Demo Card","Demo Card","Name","Alex Morgan"),("Other identification","Add Other Identification","Title","Demo ID","Demo ID","Issued by","Demo Office")]
        let numbers = ["Driver\u{2019}s license":"License number","Passport":"Passport number","Insurance card":"Member number","Membership card":"Member number","Bank account":"Account number","Social Security card":"Social Security number","Other identification":"ID number"]
        open("empty"); wait(emptyList,"the empty list"); sleep(1); keep("1empty"); measure("the empty list"); press("Add")
        for (i,kind) in kinds.enumerated() {
            if i > 0 { press("Add") }
            wait(app.staticTexts["What do you want to add?"],"the question",3); sleep(1); if i == 0 { keep("2choose"); measure("the question") }
            reach(app.buttons[kind.pick]); press(kind.pick); wait(app.staticTexts[kind.form],kind.form,3); sleep(1); keep("3form-\(i)"); measure(kind.form)
            let first = field(kind.field); reach(first); first.tap(); first.typeText(kind.text)
            if app.buttons["Done"].exists { press("Done") }
            // A document number is covered as soon as somebody goes on.
            // Digits only where the keyboard has nothing else.
            if let name = numbers[kind.pick] { let number = field(name); reach(number); number.tap(); number.typeText(["Bank account","Social Security card"].contains(kind.pick) ? "9912345" : "AB-12345"); press("Done"); wait(app.buttons["\(name), covered"],"\(kind.pick): the covered number",3); hides(kind.pick,["12345"]) }
            press("Save"); wait(app.staticTexts[kind.found].firstMatch,"\(kind.pick): its page",5); sleep(1); keep("4page-\(i)"); hides("the page",["12345"])
            press("Edit"); wait(app.buttons["Cancel"],"the form"); let next = field(kind.change); reach(next); next.tap(); next.typeText(kind.more); press("Done"); press("Save"); wait(app.buttons["Edit"],"the page again",5); sleep(1)
            if app.buttons["All Items"].exists { press("All Items") }
            wait(app.textFields["Search"],"the list",3); sleep(1)
        }
        keep("5list"); let search = app.textFields["Search"]; search.tap(); search.typeText("seaside"); sleep(1); XCTAssert(row("Seaside Library").exists || app.buttons["Seaside Library"].exists,"the search finds nothing"); XCTAssertFalse(app.buttons["Cedar Mutual"].exists,"the search finds too much")
        search.typeText(" 12345"); sleep(1); XCTAssert(app.staticTexts["Nothing found"].exists,"a covered number can be searched"); keep("6nothing")
    }
    // T-66 for documents: what was read is compared and saved, and a number stays covered outside of that page.
    func readDocuments() {
        for (kind,count,number) in [("passport",6,"L898902C3"),("license",8,"M620014479210"),("insurance",8,"5520118"),("membership",4,"221300994417")] {
            open("empty","scanned",["-kind",kind]); wait(app.buttons["Check \(count) Values"],"\(kind): what was read: \(app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.hasPrefix("Check") })",150); sleep(1); hides(kind,[number]); keep("1form-\(kind)")
            press("Save"); wait(app.staticTexts["Is this right?"],"the check",3); sleep(2); keep("2check-\(kind)"); measure("\(kind): the check")
            for i in 0..<8 where !app.buttons["Yes, Save"].exists { press("More"); sleep(2); keep("2check-\(kind)-\(i+2)") }
            press("Yes, Save"); wait(app.buttons["Edit"],"\(kind): its page",5); sleep(2); keep("3page-\(kind)"); hides("\(kind): the page",[number]); measure("\(kind): the page")
            if kind == "passport" { XCTAssert(app.staticTexts["Expired 04/15/2012"].firstMatch.exists,"an expired passport does not say so") }
        }
    }
    // In the largest letters one touch goes on to the next lines, and the answer comes at the end.
    func readLargest() {
        for look in ["light","dark"] {
            open("empty","check",big+["-look",look]); wait(app.staticTexts["Is this right?"],"the check",150); sleep(2); keep("\(look)-1"); measure("the check, \(look)")
            XCTAssertFalse(app.buttons["Yes, Save"].exists,"it can be confirmed unseen")
            for i in 2...12 where !app.buttons["Yes, Save"].exists { press("More"); sleep(2); keep("\(look)-\(i)"); measure("\(look), \(i)") }
            press("Yes, Save"); wait(app.buttons["Copy Number"],"the saved card",5)
            open("empty","scanned",big+["-look",look]); wait(app.buttons["Check 6 Values"],"what was read",150); walk("\(look)-form")
        }
    }
    // T-157: in the largest letters no date is broken, the search words are as large as the rest, and the first lines stand below each other.
    func largestWhole() throws {
        for look in ["light","dark"] {
            let more = big+["-look",look]
            for (screen,dates) in [("list",["04/09/2031","11/30/2026","12/31/2027"]),("passport",["04/09/2031","04/10/2021","05/21/1979"])] {
                // Without the pictures: the same dates are printed on them, and the test would read them there.
                open("mixed",screen,more+["-plain","YES"]); sleep(2)
                var missing = Set(dates)
                for i in 0..<14 where !missing.isEmpty {
                    let seen = try read(); missing = missing.filter { !seen.contains($0) }
                    keep("whole-\(look)-\(screen)-\(String(format:"%02d",i))"); note("\(look) \(screen) \(i): \(seen.replacingOccurrences(of:"\n",with:" | "))")
                    if !missing.isEmpty { up(screen) }
                }
                XCTAssert(missing.isEmpty,"\(look), \(screen): not in one piece: \(missing.sorted())")
            }
            open("mixed","list",more); wait(app.textFields["Search"],"the search")
            XCTAssertEqual(app.textFields["Search"].placeholderValue,"Search","\(look): too long for the largest letters")
            open("first","list",more); wait(app.buttons["Get Started"],"the first start")
            let lines = ["Cards, IDs,","Only ","No account"].map { app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@",$0)).firstMatch }
            for line in lines { wait(line,"a line of the first start",3) }
            let starts = lines.map { $0.frame.minX }
            XCTAssert((starts.max() ?? 0)-(starts.min() ?? 0) < 1,"\(look): the lines start at \(starts)")
        }
    }
    // T-77, the targets that a simulator has. For some of them iOS writes the picture into the app's temporary
    // folder. Afterwards `sim.sh traces` has to find nothing.
    func shareTargets() {
        for target in ["Print","Save to Files","Assign to Contact","Add to Shared Album","Preview","Reminders"] {
            app.launchArguments = ["-demo","full","-screen","photo","-toldSharing","YES"]; app.launch()
            wait(app.descendants(matching:.any)["picture"].firstMatch,"the picture"); press("Share Picture")
            let cell = app.cells[target].firstMatch; wait(app.cells["Print"].firstMatch,"the sheet")
            if !cell.exists, app.cells["View More"].exists { app.cells["View More"].tap() }
            for _ in 0..<3 where !cell.waitForExistence(timeout:2) { app.otherElements["ActivityListView"].firstMatch.swipeUp(velocity:.slow) }
            let name = target.replacingOccurrences(of:" ",with:"-"); wait(cell,target,1); guard cell.exists else { keep(name+"-missing"); continue }
            cell.tap(); sleep(4); keep(name); note("\(target): \(app.state == .runningForeground ? "inside the app" : "another app")")
            answerSystem()
            let save = app.buttons["Save"].firstMatch; if save.exists, save.isHittable, save.isEnabled { save.tap(); sleep(2); keep(name+"-after") }
            leaveAndReturn(); wait(app.buttons["Number, covered"],"\(target): the page after the lock")
        }
    }
    static let problems = ["canceled","failed","lockedOut","notEnrolled","turnedOff","noPasscode","unopenable","notNow","firstLockedOut","firstTurnedOff","first"]
}
