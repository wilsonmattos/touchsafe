import XCTest

// The iPad. Run with: bash iOS/sim.sh test pad [testName]
final class Pad: Hands {
    override func setUp() { super.setUp(); turn(.portrait) }
    override func tearDown() { turn(.portrait) }
    func turn(_ way: UIDeviceOrientation) { if XCUIDevice.shared.orientation != way { XCUIDevice.shared.orientation = way; sleep(2) } }

    // T-155
    func testPadWide() {
        open("full","list",["-touch","YES"])
        for (name,way) in [("upright",UIDeviceOrientation.portrait),("side",.landscapeLeft)] {
            turn(way); wait(row("Harbor Bank"),"the list"); sleep(1); keep("1\(name)")
            row("Harbor Bank").tap(); let copy = app.buttons["Copy Number"]; wait(copy,"the card",3); sleep(1); keep("2\(name)")
            XCTAssert(row("Cedar Travel Rewards").isHittable && copy.isHittable && row("Cedar Travel Rewards").frame.maxX <= copy.frame.minX,"not side by side, \(name)")
            XCTAssertFalse(app.buttons["All Items"].exists)
            row("Northwind Gold").tap(); wait(app.staticTexts["Northwind Gold"].firstMatch,"the next card",3)
        }
        app.buttons["Front picture"].tap(); wait(app.buttons["Larger"],"the picture"); sleep(1); keep("3picture"); app.buttons["Close"].tap()
        app.buttons["Edit"].tap(); wait(app.buttons["Save"],"the form"); sleep(1); keep("4form")
        turn(.portrait); sleep(1); keep("5form-turned"); XCTAssert(app.buttons["Save"].exists)
    }
    func testPadTargets() {
        for (scenario,screen) in [("full","item"),("full","photo"),("full","filled"),("full","cut"),("empty","list"),("first","list"),("unopenable","list")] {
            open(scenario,screen,["-touch","YES"]); walk("\(scenario)-\(screen)")
        }
    }
    func testPadReadFields() throws { try readFields() }
    func testPadReadLargest() { readLargest() }
    func testPadEveryKind() { everyKind() }
    func testPadReadDocuments() { readDocuments() }
    func testPadShareTargets() { shareTargets() }
    func testPadLargestWhole() throws { try largestWhole() }
    func testPadLargeText() {
        for (scenario,screen) in [("mixed","list"),("full","shown"),("full","filled"),("first","list")] { open(scenario,screen,big); walk("\(scenario)-\(screen)") }
    }
    func testPadLargeTextDark() {
        for (scenario,screen) in [("mixed","list"),("full","shown"),("mixed","passport"),("full","filled"),("full","photo"),("full","cut"),("full","settings"),("full","share"),("first","list"),("unopenable","list")] {
            open(scenario,screen,big+["-look","dark"]); walk("\(scenario)-\(screen)")
        }
    }
    // T-785: a question is 480 points wide in standard letters, and grows with the letters as far as there is room.
    func testPadQuestion() {
        for (name,more,least,most) in [("standard",[],480.0,480.0),("largest",big,700,760)] as [(String,[String],Double,Double)] {
            for (turned,way) in [("upright",UIDeviceOrientation.portrait),("side",.landscapeLeft)] {
                for look in ["light","dark"] {
                    sky("on","off",more+["-look",look]); turn(way); let stay = app.buttons["Leave It On"].firstMatch; wait(stay,"the question"); sleep(1); keep("\(name)-\(turned)-\(look)")
                    let wide = stay.frame.width+32         // each of its buttons has a row of its own
                    XCTAssert(wide >= least-1 && wide <= most+1,"\(name), \(turned): \(wide) points wide")
                    XCTAssert(app.frame.contains(stay.frame.insetBy(dx:-16,dy:0)),"\(name), \(turned): out of the screen")
                }
            }
        }
    }
    func testPadCover() throws {
        open(); wait(row("Harbor Bank"),"the list"); sleep(1); let list = try read(); XCTAssert(list.contains("Northwind") && list.contains("Juniper") && list.contains("Searchyouritems"),"the reader sees nothing: \(list)")
        switcher(); keep("switcher"); let seen = try read()
        XCTAssert(seen.contains("TouchSafe"),"the app is not in the picture: \(seen)"); XCTAssertFalse(seen.contains("Northwind") || seen.contains("Juniper") || seen.contains("Searchyouritems"),"the app switcher shows the list: \(seen)")      // Harbor Bank may lie in a window of another app, after a test that shares it
    }
}
