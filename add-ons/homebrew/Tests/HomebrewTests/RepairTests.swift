import Foundation
import Testing
@testable import HomebrewCore

/// A folder laid out like Homebrew's, with a script for `brew` that writes down what it was asked.
private struct FakeBrew {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fake-brew-" + UUID().uuidString)
    var brew: Brew { Brew(path: folder.appendingPathComponent("bin/brew").path) }

    init(installed: [String], linked: [String], outdated: [String]) throws {
        for path in ["bin", "var/homebrew/linked"] + installed.map({ "Cellar/" + $0 }) {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        for name in linked { try write("var/homebrew/linked/" + name, "") }
        let items = outdated.map { #"{"name": "\#($0)", "installed_versions": ["1"], "current_version": "2"}"# }
        try write("outdated", #"{"formulae": [\#(items.joined(separator: ","))], "casks": []}"#)
        try write("bin/brew", """
        #!/bin/sh
        cd "$(dirname "$0")/.."
        case "$1" in
          outdated)
            [ "$2" = --vulnerable ] || exec cat outdated
            echo "$*" >> asked; shift 3
            case " $* " in *" lame "*) echo "Error: Incomplete vulnerability scan" >&2; exit 1 ;; esac
            case " $* " in *" gh "*) cat outdated; exit 1 ;; esac
            echo '{"formulae": [], "casks": []}' ;;
          upgrade) echo "$*" >> asked; [ ! -f upgrade-fails ] || exit 1 ;;
          link) echo "$*" >> asked; [ ! -f link-fails ] || exit 1; [ -f keg-only ] || touch "var/homebrew/linked/$2" ;;
        esac
        """)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)
    }

    func write(_ path: String, _ text: String) throws { try text.write(to: folder.appendingPathComponent(path), atomically: true, encoding: .utf8) }
    var asked: [String] {
        ((try? String(contentsOf: folder.appendingPathComponent("asked"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
    func remove() { try? FileManager.default.removeItem(at: folder) }
}

@Test func nothingMissingRunsNothing() async throws {
    let fake = try FakeBrew(installed: ["gh", "openssl@3"], linked: ["gh"], outdated: ["gh"])
    defer { fake.remove() }
    #expect(fake.brew.linked() == ["gh"])
    #expect(await fake.brew.repair(["gh"]) == [])
    #expect(fake.asked == [])
}

@Test func aFinishedUpdateIsOnlyLinked() async throws {
    let fake = try FakeBrew(installed: ["gh", "jq"], linked: ["jq"], outdated: [])
    defer { fake.remove() }
    #expect(await fake.brew.repair(["gh", "jq"]) == [])
    #expect(fake.asked == ["link gh"])
}

@Test func aHalfDoneUpdateIsFinishedBeforeItIsLinked() async throws {
    let fake = try FakeBrew(installed: ["gh", "jq"], linked: [], outdated: ["someone/tap/jq"])
    defer { fake.remove() }
    #expect(await fake.brew.repair(["gh", "jq"]) == [])
    #expect(fake.asked == ["upgrade --formula jq", "link gh", "link jq"])
}

@Test func aHalfDoneUpdateThatCannotFinishIsNeverLinked() async throws {
    let fake = try FakeBrew(installed: ["gh", "jq"], linked: [], outdated: ["jq"])
    defer { fake.remove() }
    try fake.write("upgrade-fails", "")
    #expect(await fake.brew.repair(["gh", "jq"]) == ["jq"])
    #expect(fake.asked == ["upgrade --formula jq", "link gh"])
}

@Test func aLinkThatFailsIsReported() async throws {
    let fake = try FakeBrew(installed: ["gh"], linked: [], outdated: [])
    defer { fake.remove() }
    try fake.write("link-fails", "")
    #expect(await fake.brew.repair(["gh"]) == ["gh"])
}

@Test func removedAndKegOnlyFormulaeAreNotBroken() async throws {
    let fake = try FakeBrew(installed: ["icu4c"], linked: [], outdated: [])
    defer { fake.remove() }
    try fake.write("keg-only", "")
    #expect(await fake.brew.repair(["gone", "icu4c"]) == [])
    #expect(fake.asked == ["link icu4c"])
}

@Test func nothingIsLinkedWithoutKnowingWhatIsHalfDone() async throws {
    let fake = try FakeBrew(installed: ["gh"], linked: [], outdated: [])
    defer { fake.remove() }
    try fake.write("outdated", "Error: something")
    #expect(await fake.brew.repair(["gh"]) == ["gh"])
    #expect(fake.asked == [])
}

// MARK: The security check

private func tool(_ name: String) -> Package { Package(name: name, installed: "1", current: "2", isPinned: false, isApp: false) }

@Test func toolsAreCheckedTogether() async throws {
    let fake = try FakeBrew(installed: [], linked: [], outdated: ["gh"])
    defer { fake.remove() }
    #expect(await fake.brew.scan([tool("gh"), tool("jq")]) == ["gh 1": .vulnerable, "jq 1": .noneKnown])
    #expect(fake.asked == ["outdated --vulnerable --json=v2 gh jq"])
    #expect(await fake.brew.scan([]) == [:])
    #expect(fake.asked.count == 1)
}

@Test func oneToolThatCannotBeCheckedDoesNotHideTheOthers() async throws {
    let fake = try FakeBrew(installed: [], linked: [], outdated: ["gh"])
    defer { fake.remove() }
    #expect(await fake.brew.scan([tool("gh"), tool("lame"), tool("jq")]) == ["gh 1": .vulnerable, "lame 1": .unknown, "jq 1": .noneKnown])
    #expect(await fake.brew.scan([tool("lame")]) == ["lame 1": .unknown])
}
