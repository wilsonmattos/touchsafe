// What stands in an empty field of a document, to show what belongs there.
extension Field {
    static let examples: [Field:String] = [.name:"Alex Morgan",.country:"United States",.authority:"Department of State",.state:"Florida",.licenseClass:"E",.address:"Street, city",.insurer:"Such as Blue Ridge Health",
        .group:"On the card",.plan:"Such as Family PPO",.rxBIN:"Six digits",.rxPCN:"On the card",.organization:"Such as Seaside Library",.phone:"On the card",.text:"What you want to keep",
        .notes:"Anything else",.pin:"If it has one",.billing:"Street, city",.accountType:"Such as Checking",.routing:"Nine digits",.wireRouting:"If it is another one",
        .swift:"8 or 11 letters and digits",.iban:"For an account abroad",.plate:"Such as KTW 482",.vin:"17 letters and digits",.year:"Such as 2019",.ssn:"Nine digits"]
}
