import Foundation

// Random runs about the Recovery Key, see KeySimulation.swift. The usual run plays a few that failed before a replaced key was
// refused, or that notice a wrong rule put in on purpose: 1 a key in between that is taken for a moment; 16 a key that was
// probably replaced and connects, and Get My Items that brings nothing and says so, brings back what was deleted, or brings an
// item twice; 17 a change of the key that is undone, because an earlier one of that device lost; 25 Get My Items that claims to
// know what it left behind; 26 a visit to iCloud that never ends; 27 one that goes from key to key for good, after both changes
// of one device lost; 11 to 14 begin as KeySimulation.Opening says: a device that goes back to a key in between, one that leaves
// those that followed it, a listed file that never arrives, and a late file with a key that is over.
// SEEDS=1-500 plays others, about a second each, and then everything that can happen must have happened.
enum KeyRunTests { @MainActor static func run() async {
    await test("T-715 random runs with changed keys, Start Overs, ends of the app, lost devices and a slow iCloud in any order end on one Recovery Key that was never replaced, with every item and picture") {
        let ends = ProcessInfo.processInfo.environment["SEEDS"]?.split(separator:"-").compactMap { UInt64($0) }
        let seeds: [UInt64] = ends.map { Array($0.first!...$0.last!) } ?? [1,2,3,4,9,11,12,13,14,16,17,25,26,27]
        let found = await KeyRuns.run(seeds,enough:seeds.count > 25 ? 500 : 1)
        if found.wrong.count == 1 { print(found.wrong[0].2.joined(separator:"\n")) }
        for (name,n) in found.counts.sorted(by:{ $0.key < $1.key }) { print("       \(n) \(name)") }
        try expect(found.wrong.isEmpty,"\(found.wrong.count) runs failed")
        let all = ["a Start Over that did not finish","a Not Put Back folder","the app ended in a Start Over","the app ended while the key changed","a device lost","connected with a typed key","the way out of a device left behind","Get My Items","both changes of one device lost","changed again after both were lost","a note in between away after a new start","a device from a drawer","a listed file that never arrives","a late file with a key that is over"]
        for name in ["a key changed","a Start Over","connected with one touch"]+(seeds.count >= 100 ? all : []) where seeds.count > 1 { try expect(found.counts[name,default:0] > 0,"never happened: \(name)") }
    }
} }
