import UIKit
import XCTest

// The search with pills, with real touches.
extension Taps {
    // T-53: a comma or Return makes a pill, any pill fits, one touch on the cross empties it all.
    func testSearchPills() {
        for (look,more) in [("light",[String]()),("dark",[]),("big",big)] {
            open("mixed","list",["-look",look == "big" ? "light" : look]+more)
            let search = app.textFields["Search"], clear = app.buttons["Clear search"]
            wait(search,"the search"); XCTAssertFalse(clear.exists,"\(look): a clear button over an empty field")
            search.tap(); search.typeText("harbor,"); wait(app.buttons["Remove harbor"],"\(look): the first pill",3)
            search.typeText("juniper\n"); wait(app.buttons["Remove juniper"],"\(look): the second pill, by Return",3)
            search.typeText("pa"); sleep(1)
            XCTAssert(row("Harbor Bank").exists && row("Juniper Credit Union").exists || look == "big","\(look): the cards are not listed")
            XCTAssertFalse(row("Driver\u{2019}s License").exists,"\(look): the search finds too much")
            keep("1pills-\(look)")
            // One pill off, and the other stays.
            app.buttons["Remove harbor"].tap(); sleep(1)
            XCTAssertFalse(app.buttons["Remove harbor"].exists,"\(look): the pill stays"); XCTAssert(app.buttons["Remove juniper"].exists,"\(look): the other pill went too")
            XCTAssertEqual(search.value as? String,"pa","\(look): the text was lost")
            // One touch on the clear button empties the text and the pills.
            wait(clear,"\(look): Clear"); clear.tap(); sleep(1)
            XCTAssertFalse(app.buttons["Remove juniper"].exists || clear.exists,"\(look): something is left"); XCTAssertEqual(search.value as? String,search.placeholderValue,"\(look): text is left")
            keep("2cleared-\(look)")
        }
    }
}
