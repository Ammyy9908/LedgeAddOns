import Foundation
import Testing
@testable import HomebrewCore

@Test func aCommandGivesBackWhatItWroteAndHowItEnded() async throws {
    let result = try await Command.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"], deadline: 10)
    #expect(result.status == 3)
    #expect(String(decoding: result.output, as: UTF8.self) == "out\n")
    #expect(result.errors == "err\n")
}

@Test func moreOutputThanAPipeHoldsDoesNotHang() async throws {
    let result = try await Command.run("/bin/sh", ["-c", "head -c 1000000 /dev/zero"], deadline: 10)
    #expect(result.output.count == 1_000_000)
}

@Test func brewNeverUpdatesItselfUnasked() async throws {
    let result = try await Command.run("/usr/bin/env", [], deadline: 10)
    let lines = Set(String(decoding: result.output, as: UTF8.self).split(separator: "\n"))
    #expect(lines.isSuperset(of: ["HOMEBREW_NO_AUTO_UPDATE=1", "HOMEBREW_NO_ANALYTICS=1"]))
}

@Test func aCommandThatHangsIsStopped() async throws {
    let started = Date()
    #expect(try await Command.run("/bin/sleep", ["30"], deadline: 0.3).status != 0)
    #expect(Date().timeIntervalSince(started) < 5)
}

@Test func stoppingTheAddOnStopsTheCommand() async throws {
    let started = Date()
    let task = Task { try await Command.run("/bin/sleep", ["30"], deadline: 60) }
    try await Task.sleep(for: .milliseconds(300))
    task.cancel()
    _ = try? await task.value
    #expect(Date().timeIntervalSince(started) < 5)
}

@Test func aProgramThatIsNotThereThrows() async {
    await #expect(throws: (any Error).self) { try await Command.run("/nowhere/brew", [], deadline: 1) }
}
