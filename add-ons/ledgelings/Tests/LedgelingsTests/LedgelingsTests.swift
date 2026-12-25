import Foundation
import Testing
@testable import LedgelingsCore

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Test(arguments: Companion.allCases) func everyPoseIsWholeAndUsesColoursItHas(companion: Companion) {
    for pose in Companion.Pose.allCases {
        let frames = [companion.sprite(pose), companion.sprite(pose, frame: 1)]
        #expect(frames[0] != frames[1], "\(pose) doesn't move")
        for sprite in frames {
            #expect(sprite.rows.count == 15 && Set(sprite.rows.map(\.count)).count == 1, "\(pose) is uneven")
            #expect(sprite.rows.joined().allSatisfy { $0 == "." || sprite.palette[$0] != nil }, "\(pose) uses a colour it hasn't")
            #expect(sprite.image()?.width == sprite.width)
        }
    }
}

@Test func theOutlineGoesRoundThePictureOnly() {
    let grid = Sprite(rows: ["x"], palette: ["x": 1]).colours()
    #expect(grid == [[nil, Sprite.ink, nil], [Sprite.ink, 1, Sprite.ink], [nil, Sprite.ink, nil]])
}

@Test func itFollowsClaudeThroughATurn() {
    var claude = ClaudeWatch()
    func send(_ name: String, _ more: [String: Any] = [:], session: String = "a", after: Double = 0) -> Bool {
        claude.apply(more.merging(["session_id": session, "hook_event_name": name]) { $1 }, at: start.addingTimeInterval(after))
    }
    #expect(claude.work(at: start) == .idle)
    #expect(!send("UserPromptSubmit"))
    #expect(claude.work(at: start) == .working(nil))
    _ = send("PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/x/ContentView.swift"]], after: 1)
    #expect(claude.work(at: start) == .working(.init(text: "Editing ContentView.swift", symbol: "pencil")))
    _ = send("PermissionRequest", ["tool_name": "Bash"], after: 2)
    _ = send("UserPromptSubmit", session: "b", after: 3)
    #expect(claude.work(at: start) == .asking, "one that needs you comes before one at work")
    #expect(send("Stop", after: 4))
    #expect(claude.work(at: start) == .working(nil))
    #expect(claude.work(at: start.addingTimeInterval(3600)) == .idle, "a session that went quiet is over")
    #expect(!send("Stop", session: "never seen"))
}

@Test func commandsShowNoSecrets() {
    #expect(ClaudeWatch.commandName("cd /x && FOO=1 swift build -c release") == "swift build")
    #expect(ClaudeWatch.commandName("curl -H 'Authorization: Bearer abc'") == "curl")
    #expect(ClaudeWatch.commandName("TOKEN=abc ./deploy.sh") == "a command")
    #expect(ClaudeWatch.commandName("mysql -psecret") == "mysql")
    #expect(ClaudeWatch.commandName("") == "a command")
}

@Test func careEarnsStarsOnlyWhenItWasWanted() {
    var care = Care(name: "Biscuit", now: start)
    care.feed(at: start.addingTimeInterval(60))
    care.play(at: start.addingTimeInterval(60))
    #expect(care.stars == 0)
    let later = start.addingTimeInterval(6 * 3600)
    #expect(care.mood(at: later) == .peckish)
    care.feed(at: later)
    #expect(care.mood(at: later) == .bored)
    care.play(at: later)
    #expect(care.stars == 2 && care.mood(at: later) == .fine)
}

@Test func whatItDoesFollowsWhatsAsked() {
    func act(asked: Act? = nil, _ claude: ClaudeWatch.Work = .idle, napping: Bool = false, wandering: Bool = false, still: Bool = false) -> Act {
        .choose(asked: asked, claude: claude, napping: napping, wandering: wandering, still: still)
    }
    #expect(act(asked: .leap, .working(nil)) == .leap)
    #expect(act(.working(nil), napping: true) == .work)
    #expect(act(.asking, napping: true, wandering: true) == .sit)
    #expect(act(napping: true, wandering: true) == .sleep)
    #expect(act(wandering: true) == .walk)
    #expect(act(asked: .leap, still: true) == .sit && act(wandering: true, still: true) == .sit)
}

@Test func connectingLeavesTheAgentsAddOnsHooksAlone() throws {
    let agents = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"nc x # ledge-agents"}]}]}}"#
    let command = ClaudeHooks.command(socket: "/a b/hooks.sock")
    let on = try ClaudeHooks.connect(Data(agents.utf8), command: command)
    #expect(ClaudeHooks.isConnected(on) && !ClaudeHooks.isConnected(Data(agents.utf8)))
    #expect(try ClaudeHooks.connect(on, command: command) == on, "connecting twice adds nothing")
    // The Agents add-on finds its own by the end of the command, so neither may end like the other.
    #expect(!command.hasSuffix("# ledge-agents"))
    let off = try JSONSerialization.jsonObject(with: ClaudeHooks.disconnect(on)) as? NSDictionary
    #expect(off == (try JSONSerialization.jsonObject(with: Data(agents.utf8)) as? NSDictionary))
}

@Test func aSettingsFileItCantReadIsLeftAlone() {
    #expect(throws: ClaudeHooks.Unreadable.self) { try ClaudeHooks.connect(Data("not json".utf8), command: "x") }
}

@Test(arguments: Companion.allCases) func everySoundIsShortCleanAndItsOwn(companion: Companion) {
    let sounds = Voice.Moment.allCases.map { Voice.samples(companion, $0) }
    for sound in sounds {
        #expect(sound.count < Int(Voice.rate * 1.3))
        #expect(sound.allSatisfy { abs($0) <= 0.81 })
        #expect(abs(sound.first ?? 1) < 0.01 && abs(sound.last ?? 1) < 0.01, "it would click")
    }
    #expect(Set(sounds).count == sounds.count)
}
