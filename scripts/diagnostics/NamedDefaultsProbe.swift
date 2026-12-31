// Standalone Foundation diagnostic: no NutriPlanr, Swift Testing, JSON, or UI.
import Foundation
import Dispatch

let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 2, let workers = Int(args[0]), (1...32).contains(workers),
      ["during", "after"].contains(args[1]) else {
    print("Usage: swift NamedDefaultsProbe.swift WORKERS(1...32) during|after")
    exit(2)
}
let rounds = 40
let concurrentCleanup = args[1] == "during"
let prefix = "PortablePreferencesProbe.\(UUID())"
func name(_ worker: Int, _ round: Int) -> String { "\(prefix).\(worker).\(round)" }

final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var misses = 0
    func miss() { lock.lock(); defer { lock.unlock() }; misses += 1 }
}
let results = Results()
DispatchQueue.concurrentPerform(iterations: workers) { worker in
    for round in 0..<rounds {
        let suite = name(worker, round)
        let defaults = UserDefaults(suiteName: suite)!
        for step in 0..<3 {
            let payload = Data("\(worker):\(round):\(step)".utf8)
            defaults.set(payload, forKey: "probe")
            if defaults.data(forKey: "probe") != payload { results.miss() }
        }
        if concurrentCleanup { defaults.removePersistentDomain(forName: suite) }
    }
}
if !concurrentCleanup {
    for worker in 0..<workers {
        for round in 0..<rounds {
            let suite = name(worker, round)
            UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
        }
    }
}
print("workers=\(workers), cleanup=\(args[1]), wrong immediate readbacks: \(results.misses)/\(workers*rounds*3)")
exit(results.misses == 0 ? 0 : 1)
