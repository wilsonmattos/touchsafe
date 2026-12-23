import Foundation

// Random runs about the Recovery Key, see KeySimulation.swift. The usual run plays a few that failed before a replaced key was
// refused: a set-aside key and a changed one taken again by itself, one typed, and devices that never came together.
// SEEDS=1-500 plays others, about a second each, and then everything that can happen must have happened.
enum KeyRunTests { @MainActor static func run() async {
    await test("T-715 random runs with changed keys, Start Overs, ends of the app, lost devices and a slow iCloud in any order end on one Recovery Key that was never replaced, with every item and picture") {
        let ends = ProcessInfo.processInfo.environment["SEEDS"]?.split(separator:"-").compactMap { UInt64($0) }
        let seeds: [UInt64] = ends.map { Array($0.first!...$0.last!) } ?? [1,2,3,4,5,8,14,16]
        let found = await KeyRuns.run(seeds,enough:seeds.count > 25 ? 500 : 1)
        if found.wrong.count == 1 { print(found.wrong[0].2.joined(separator:"\n")) }
        for (name,n) in found.counts.sorted(by:{ $0.key < $1.key }) { print("       \(n) \(name)") }
        try expect(found.wrong.isEmpty,"\(found.wrong.count) runs failed")
        let all = ["a Start Over that did not finish","a Not Put Back folder","the app ended in a Start Over","the app ended while the key changed","a device lost","connected with a typed key","the way out of a device left behind","Get My Items"]
        for name in ["a key changed","a Start Over","connected with one touch"]+(seeds.count >= 100 ? all : []) where seeds.count > 1 { try expect(found.counts[name,default:0] > 0,"never happened: \(name)") }
    }
} }
