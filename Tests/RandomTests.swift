import Foundation

// Thousands of random runs, see Simulation.swift.
//   bash test.sh T-101           a few hundred
//   bash random.sh 100000        as many as wanted, on all cores
//   bash random.sh --seed 4711   one run again, with every step
enum RandomTests { @MainActor static func run() async {
    await test("T-101 random runs of several devices lose nothing") {
        let first: UInt64 = 1, runs = 300
        let found = await Task.detached { Many.run(first..<first+UInt64(runs)) }.value
        print("       \(found.runs) runs, \(found.steps) steps")
        if let (seed,wrong) = found.wrong.first { Many.explain(seed); throw Failed(message:"seed \(seed): \(wrong.check): \(wrong.message)") }
        for name in ["a photo sealed again after Delete for Good met a Put Back","answers a question","a new name after an older vault","the app ended halfway","a form saved after news arrived"] {
            try expect(found.counts.all[name,default:0] > 0,"never happened: \(name)")
        }
    }
} }

enum Many {
    struct Found: @unchecked Sendable { var runs = 0, steps = 0, counts = Counts(), wrong: [(UInt64,Wrong)] = [] }
    // On all cores, or on as many as CORES says. Stops early after enough failures.
    static let cores = ProcessInfo.processInfo.environment["CORES"].flatMap(Int.init) ?? ProcessInfo.processInfo.activeProcessorCount
    static func run(_ seeds: Range<UInt64>,enough: Int = 1) -> Found {
        let lock = NSLock()
        nonisolated(unsafe) var all = Found(), next = seeds.lowerBound
        DispatchQueue.concurrentPerform(iterations:max(1,cores)) { _ in
            while true {
                let seed: UInt64? = lock.withLock { guard next < seeds.upperBound, all.wrong.count < enough else { return nil }; next += 1; return next-1 }
                guard let seed else { return }
                let one = Simulation.run(seed)
                lock.withLock {
                    all.runs += 1; all.steps += one.steps; all.counts.add(one.counts)
                    if let wrong = one.wrong { all.wrong.append((seed,wrong)) }
                }
            }
        }
        all.wrong.sort { $0.0 < $1.0 }
        return all
    }
    // The shortest beginning of this run that still fails, step by step.
    static func explain(_ seed: UInt64) {
        let full = Simulation.run(seed)
        let limit = full.wrong == nil ? Int.max : (0...full.steps).first { Simulation.run(seed,limit:$0).wrong != nil } ?? Int.max
        let run = Simulation.run(seed,limit:limit,speak:true)
        print(run.log.joined(separator:"\n"))
        print(run.wrong.map { "seed \(seed) after \(run.steps) steps: \($0.check): \($0.message)" } ?? "seed \(seed): nothing wrong after \(run.steps) steps")
    }
}
