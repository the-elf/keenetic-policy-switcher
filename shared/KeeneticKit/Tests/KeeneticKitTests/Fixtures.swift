import Foundation

/// Loads a JSON fixture from the shared repo-root `fixtures/` folder, so the
/// Go and Swift test suites read the exact same files.
///
/// SwiftPM can't bundle resources that sit above the package root, and
/// `fixtures/` must stay where it is (the Go tests depend on it), so the
/// folder is located from this source file's path via `#filePath` instead
/// of a resource bundle. Caveat: this requires a source checkout of the
/// repository — it works for `swift test` and for Xcode, but not for a
/// package built or tested detached from the repo.
enum Fixtures {
    private static let directory = URL(filePath: #filePath)  // .../Tests/KeeneticKitTests/Fixtures.swift
        .deletingLastPathComponent()                         // KeeneticKitTests
        .deletingLastPathComponent()                         // Tests
        .deletingLastPathComponent()                         // KeeneticKit
        .deletingLastPathComponent()                         // shared
        .deletingLastPathComponent()                         // repo root
        .appending(path: "fixtures")

    static func data(_ name: String) -> Data {
        let url = directory.appending(path: "\(name).json")
        guard let data = try? Data(contentsOf: url) else {
            fatalError("fixture \(name).json not found at \(url.path) — tests need a source checkout of the repo")
        }
        return data
    }
}
