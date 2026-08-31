import Foundation

/// Loads a JSON fixture from the shared repo-root `fixtures/` folder,
/// bundled into the test target as a folder reference (see ios/project.yml)
/// so the Go and iOS test suites read the exact same files.
enum Fixtures {
    static func data(_ name: String) -> Data {
        guard let url = Bundle(for: FixturesAnchor.self).url(forResource: name, withExtension: "json", subdirectory: "fixtures") else {
            fatalError("fixture \(name).json not found in test bundle")
        }
        return try! Data(contentsOf: url)
    }
}

private final class FixturesAnchor {}
