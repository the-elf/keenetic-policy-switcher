import Foundation
import Testing

// Guards for the installer's constants (ТЗ §16.5).
//
// The installer itself is system integration and is verified by hand (§11.3,
// §16.6). What these tests cover is the failure mode that hand-testing on the
// development Mac misses: the constants describing the package live in four
// places — `project.yml`, `build-installer.sh`, `packaging/` and
// `macos/README.md` — and a mismatch between them produces no error at build or
// install time. The package installs happily, and the login agent then points at
// a path that does not exist, so autostart silently never happens.
//
// These read the real files from the checkout (via `#filePath`, like the shared
// `Fixtures` helper) rather than restating their values, which is the whole
// point: a copy of a constant here would drift exactly as the originals do.

private enum Packaging {
    static let macosDirectory = URL(filePath: #filePath)  // .../KeeneticPolicySwitcherMacTests/PackagingConsistencyTests.swift
        .deletingLastPathComponent()                      // KeeneticPolicySwitcherMacTests
        .deletingLastPathComponent()                      // macos

    static func text(_ relativePath: String) throws -> String {
        let url = macosDirectory.appending(path: relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            Issue.record("\(relativePath) not found at \(url.path) — these tests need a source checkout")
            throw CocoaError(.fileNoSuchFile)
        }
        return text
    }

    static func plist(_ relativePath: String) throws -> [String: Any] {
        let url = macosDirectory.appending(path: relativePath)
        let data = try Data(contentsOf: url)
        let parsed = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(parsed as? [String: Any], "\(relativePath) is not a dictionary")
    }

    /// First capture group of `pattern` in `text`, or a recorded failure.
    static func capture(_ pattern: String, in text: String, _ what: String) throws -> String {
        let regex = try Regex(pattern)
        guard let match = try regex.firstMatch(in: text),
              let captured = match[1].substring
        else {
            Issue.record("could not find \(what) (/\(pattern)/)")
            throw CocoaError(.formatting)
        }
        return String(captured)
    }

    static let loginAgentPath = "packaging/com.keeneticpolicyswitcher.macos.login.plist"
}

@Suite struct PackagingConsistencyTests {
    // MARK: - Names and identifiers

    @Test func installerScriptBuildsTheTargetFromProjectYml() throws {
        let name = try Packaging.capture(#"(?m)^name: (.+)$"#, in: Packaging.text("project.yml"), "target name in project.yml")
        let appName = try Packaging.capture(#"(?m)^APP_NAME=(.+)$"#, in: Packaging.text("build-installer.sh"), "APP_NAME in build-installer.sh")
        #expect(appName == name, "build-installer.sh builds a scheme that project.yml does not define")
    }

    @Test func loginAgentLabelDerivesFromTheAppBundleIdentifier() throws {
        let bundleID = try Packaging.capture(
            #"PRODUCT_BUNDLE_IDENTIFIER: (\S+)"#, in: Packaging.text("project.yml"), "PRODUCT_BUNDLE_IDENTIFIER")
        let label = try #require(try Packaging.plist(Packaging.loginAgentPath)["Label"] as? String)
        #expect(label == "\(bundleID).login")
    }

    @Test func loginAgentFileIsNamedAfterItsLabel() throws {
        let label = try #require(try Packaging.plist(Packaging.loginAgentPath)["Label"] as? String)
        #expect(Packaging.loginAgentPath == "packaging/\(label).plist",
                "launchd matches the file name against the Label; a mismatch makes the agent unloadable by label")
    }

    @Test func installerShipsTheLoginAgentUnderItsOwnName() throws {
        let fileName = (Packaging.loginAgentPath as NSString).lastPathComponent
        let script = try Packaging.text("build-installer.sh")
        #expect(script.contains("packaging/\(fileName)"), "build-installer.sh does not stage \(fileName)")
        #expect(script.contains("LaunchAgents/\(fileName)"), "build-installer.sh does not install \(fileName) into LaunchAgents")
    }

    @Test func packageIdentifierMatchesTheDistributionReference() throws {
        let fromScript = try Packaging.capture(
            #"--identifier (\S+)"#, in: Packaging.text("build-installer.sh"), "--identifier in build-installer.sh")
        let distribution = try Packaging.text("packaging/Distribution.xml")
        #expect(distribution.contains(#"<pkg-ref id="\#(fromScript)">"#),
                "Distribution.xml does not reference the package identifier that pkgbuild stamps")
        #expect(distribution.contains(#"<pkg-ref id="\#(fromScript)"/>"#),
                "the single choice in Distribution.xml does not point at that package identifier")
    }

    // MARK: - The path the login agent launches

    @Test func loginAgentOpensTheInstalledApplication() throws {
        let name = try Packaging.capture(#"(?m)^name: (.+)$"#, in: Packaging.text("project.yml"), "target name in project.yml")
        let arguments = try #require(try Packaging.plist(Packaging.loginAgentPath)["ProgramArguments"] as? [String])
        #expect(arguments == ["/usr/bin/open", "/Applications/\(name).app"],
                "the login agent must open the app at the fixed path the non-relocatable package installs it to")
    }

    @Test func loginAgentRunsAtLoginAndDoesNotRestartAfterQuit() throws {
        let agent = try Packaging.plist(Packaging.loginAgentPath)
        #expect(agent["RunAtLoad"] as? Bool == true)
        #expect(agent["LimitLoadToSessionType"] as? String == "Aqua")
        #expect(agent["KeepAlive"] == nil, "KeepAlive would relaunch the app after Quit (ТЗ §16.3)")
    }

    @Test func packageIsNotRelocatable() throws {
        let script = try Packaging.text("build-installer.sh")
        #expect(script.contains("Set :0:BundleIsRelocatable false"),
                "without this the installer may update a copy of the app found elsewhere, leaving the login agent's path stale")
        #expect(script.contains("--ownership recommended"),
                "launchd ignores a LaunchAgent that is not owned by root:wheel")
    }

    // MARK: - Platform constraints

    @Test func distributionAllowsExactlyTheDeploymentTarget() throws {
        let deploymentTarget = try Packaging.capture(
            #"macOS: "([\d.]+)""#, in: Packaging.text("project.yml"), "macOS deploymentTarget in project.yml")
        let minimumOS = try Packaging.capture(
            #"<os-version min="([\d.]+)""#, in: Packaging.text("packaging/Distribution.xml"), "os-version in Distribution.xml")
        #expect(minimumOS == deploymentTarget)

        let major = try #require(deploymentTarget.split(separator: ".").first)
        #expect(try Packaging.text("README.md").contains("macOS \(major)+"),
                "macos/README.md advertises a different minimum macOS than the package enforces")
    }

    @Test func distributionAndBuildAgreeOnArchitectures() throws {
        let architectures = try Packaging.capture(
            #"hostArchitectures="([^"]+)""#, in: Packaging.text("packaging/Distribution.xml"), "hostArchitectures")
        let script = try Packaging.text("build-installer.sh")
        let built = try Packaging.capture(#"'ARCHS=([^']+)'"#, in: script, "ARCHS in build-installer.sh")

        #expect(architectures.split(separator: ",").map(String.init).sorted()
                == built.split(separator: " ").map(String.init).sorted(),
                "the package would refuse to install on an architecture it was built for, or accept one it was not")

        for architecture in architectures.split(separator: ",") {
            #expect(script.contains("-verify_arch") && script.contains(String(architecture)),
                    "build-installer.sh does not verify the \(architecture) slice it promises")
        }
    }

    // MARK: - Documentation

    @Test func readmeNamesThePackageTheScriptActuallyProduces() throws {
        let version = try Packaging.capture(
            #"MARKETING_VERSION: "([^"]+)""#, in: Packaging.text("project.yml"), "MARKETING_VERSION")
        let fileName = try Packaging.capture(
            #"PKG="\$BUILD/([^"]+)\.pkg""#, in: Packaging.text("build-installer.sh"), "PKG in build-installer.sh")
        let expected = fileName.replacingOccurrences(of: "$VERSION", with: version) + ".pkg"
        #expect(try Packaging.text("README.md").contains(expected),
                "macos/README.md points the reader at a file name the script does not write")
    }

    @Test func readmeDocumentsBothScripts() throws {
        let readme = try Packaging.text("README.md")
        for script in ["install.sh", "build-installer.sh"] {
            #expect(readme.contains(script), "macos/README.md does not say what \(script) is for")
        }
    }

    @Test func readmeListsEveryPathTheInstallerWrites() throws {
        let readme = try Packaging.text("README.md")
        let name = try Packaging.capture(#"(?m)^name: (.+)$"#, in: Packaging.text("project.yml"), "target name in project.yml")
        let agentFileName = (Packaging.loginAgentPath as NSString).lastPathComponent
        // Both paths have to stay in the README: they are also the uninstall instructions.
        #expect(readme.contains("/Applications/\(name).app"))
        #expect(readme.contains("/Library/LaunchAgents/\(agentFileName)"))
    }
}
