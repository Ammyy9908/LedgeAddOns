import CoreAudio
import Foundation
import LedgeKit
import Testing
@testable import ClackCore

private func event(_ control: String, _ action: SurfaceEvent.Action, item: String? = nil) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.notchPage, control: control, action: action, item: item)
}

@Test func everyKeyboardHasEveryClip() {
    for sound in Sound.allCases where sound.source == nil {
        let clips = sound.clips()
        #expect(Set(clips.keys) == Set(Clip.names))
        for (name, samples) in clips {
            let peak = samples.map { abs(Int($0)) }.max() ?? 0
            #expect((300...32_000).contains(peak), "\(sound) \(name)")
            // Under a fifth of a second, and its hit comes at once: a late one feels like lag.
            #expect(Double(samples.count) / Sound.rate < 0.2)
            #expect(Double(samples.firstIndex { abs(Int($0)) >= peak * 3 / 10 } ?? .max) / Sound.rate < 0.002, "\(sound) \(name)")
        }
    }
}

@Test func aLetterComesUpWithTheRecordingItWentDownWith() {
    var hands = Hands()
    let first = hands.clip(for: KeyPress(.other, isDown: true))!, second = hands.clip(for: KeyPress(.other, isDown: true))!
    #expect(first != second)
    #expect(hands.clip(for: KeyPress(.space, isDown: true)) == "space.down")
    #expect(hands.clip(for: KeyPress(.other, isDown: false)) == first.replacingOccurrences(of: "down", with: "up"))
    #expect(hands.clip(for: KeyPress(.other, isDown: false)) == second.replacingOccurrences(of: "down", with: "up"))
    // A key held since before listening began.
    #expect(hands.clip(for: KeyPress(.other, isDown: false)) == nil)
    for _ in 0..<50 { #expect(Clip.names.contains(hands.clip(for: KeyPress(.other, isDown: true))!)) }
}

@Test func nothingSoundsUntilOneIsChosen() {
    var model = ClackModel()
    let press = KeyPress(.other, isDown: true)
    #expect(!model.saved.sounds(press, musicPlaying: false, headphones: true))
    #expect(model.handle(event("sounds", .pressed, item: "clicky")) == .sample(.clicky))
    #expect(model.saved.on && model.saved.sound == .clicky)
    #expect(model.saved.sounds(press, musicPlaying: true, headphones: false))
    #expect(model.handle(event("sounds", .pressed, item: "nope")) == nil)
    _ = model.handle(event("power", .pressed))
    #expect(!model.saved.on)
    // The page's slider runs from 0 to 1, settings' from 0 to 100.
    _ = model.handle(event("level", .changed(0.25)))
    #expect(model.saved.volume == 0.25)
    _ = model.handle(event("volume", .changed(40)))
    #expect(model.saved.volume == 0.4)
}

@Test func quietSettingsAreKept() {
    var saved = Saved()
    let down = KeyPress(.space, isDown: true), up = KeyPress(.space, isDown: false)
    saved.on = true
    saved.releases = false
    #expect(saved.sounds(down, musicPlaying: false, headphones: false) && !saved.sounds(up, musicPlaying: false, headphones: false))
    saved.quietWithMusic = true
    #expect(!saved.sounds(down, musicPlaying: true, headphones: true))
    saved.output = Output.headphonesOnly
    #expect(!saved.sounds(down, musicPlaying: false, headphones: false) && saved.sounds(down, musicPlaying: false, headphones: true))
}

@Test func modifiersAndClicksSoundOnlyWhenAsked() {
    var saved = Saved()
    saved.on = true
    let command = KeyPress(.modifier, isDown: true), click = KeyPress(.click, isDown: true)
    #expect(saved.sounds(command, musicPlaying: false, headphones: false) && !saved.sounds(click, musicPlaying: false, headphones: false))
    saved.modifiers = false
    saved.clicks = true
    #expect(!saved.sounds(command, musicPlaying: false, headphones: false) && saved.sounds(click, musicPlaying: false, headphones: false))
    // Caps Lock goes down and never up, which mustn't put the letters out of step.
    var hands = Hands()
    _ = hands.clip(for: command)
    let letter = hands.clip(for: KeyPress(.other, isDown: true))!
    #expect(hands.clip(for: KeyPress(.other, isDown: false)) == letter.replacingOccurrences(of: "down", with: "up"))
}

@Test func pitchVariesByAsMuchAsAsked() {
    var saved = Saved()
    #expect(saved.speed(1) == 1)
    saved.pitch = 1
    #expect(saved.speed(-1) < 0.85 && saved.speed(1) > 1.15)
    let ramp = (0..<100).map(Float.init)
    #expect(Clip.shifted(ramp, speed: 1) == Array(ramp.dropLast()))
    #expect(Clip.shifted(ramp, speed: 2)[10] == 20 && Clip.shifted(ramp, speed: 0.5)[11] == 5.5)
    #expect(Clip.shifted([1], speed: 2) == [1] && Clip.shifted([], speed: 2).isEmpty)
}

@Test func anUnpluggedOutputShowsTheMacsOwn() throws {
    var model = ClackModel()
    model.outputs = [.init(id: 1, uid: "desk", name: "Desk speakers")]
    #expect(model.handle(event("output", .picked("desk"))) == nil)
    func shown() -> String? {
        for row in model.settingsPage().sections.flatMap(\.rows) where row.id == "output" {
            if case .picker(_, let selected) = row.control { return selected }
        }
        return nil
    }
    #expect(shown() == "desk")
    model.outputs = []
    try model.settingsPage().validate()
    #expect(shown() == Output.system && model.saved.output == "desk")
    #expect(model.handle(event("sound", .pressed)) == .preview(model.saved.sound))
}

@Test func headphonesAreToldFromSpeakers() {
    #expect(Output.isHeadphones(transport: kAudioDeviceTransportTypeBuiltIn, source: Output.fourCC("hdpn")))
    #expect(!Output.isHeadphones(transport: kAudioDeviceTransportTypeBuiltIn, source: Output.fourCC("ispk")))
    #expect(!Output.isHeadphones(transport: kAudioDeviceTransportTypeBuiltIn, source: nil))
    #expect(Output.isHeadphones(transport: kAudioDeviceTransportTypeBluetooth, source: nil))
    #expect(!Output.isHeadphones(transport: kAudioDeviceTransportTypeHDMI, source: nil))
}

@Test func surfacesAreValidAndSayWhyItCantListen() throws {
    var model = ClackModel()
    for on in [false, true] {
        model.saved.on = on
        try model.page().validate()
        try model.settingsPage().validate()
    }
    #expect(model.page().screen.content.tiles.allSatisfy { $0.image != nil })
    model.problem = "Allow Ledge Accessibility."
    try model.page().validate()
    #expect(String(describing: model.page()).contains("Allow Ledge Accessibility."))
}

@Test func settingsSurviveAFieldThatNoLongerReads() throws {
    let saved = try JSONDecoder().decode(Saved.self, from: Data(#"{"on":true,"sound":"gone","volume":7}"#.utf8))
    #expect(saved.on && saved.sound == .smooth && saved.volume == 1 && saved.releases)
}

@Test func aSoundIsInstalledBeforeItsUsedAndCanBeRemoved() throws {
    var model = ClackModel()
    func press(_ button: String) -> ClackModel.Effect? { model.handle(event("sound.alpaca", .pressed, item: button)) }
    #expect(press("use") == nil && press("play") == nil && model.handle(event("sounds", .pressed, item: "alpaca")) == nil)
    #expect(press("install") == .install(.alpaca))
    #expect(press("install") == nil)  // Already on its way.
    try model.settingsPage().validate()
    model.installing = []
    model.installed.insert(.alpaca)
    #expect(press("play") == .preview(.alpaca) && press("use") == .sample(.alpaca) && model.saved.sound == .alpaca)
    try model.settingsPage().validate()
    try model.page().validate()
    #expect(press("remove") == .remove(.alpaca) && model.saved.sound == .smooth)
    // The ones Clack comes with stay.
    #expect(model.handle(event("sound.deep", .pressed, item: "remove")) == nil && model.installed.contains(.deep))
}

@Test func anInstalledSoundFillsEveryClipAndHitsAtOnce() throws {
    // Twenty silent milliseconds, a loud hit, then a long tail.
    let raw = [Float](repeating: 0, count: 960) + (0..<20_000).map { 0.9 * exp(-Float($0) / 2_000) * ($0 % 2 == 0 ? 1 : -1) }
    let samples = Recording.trimmed(raw, gain: 4)
    let peak = samples.map { abs(Int($0)) }.max()!
    #expect((15_000...22_000).contains(peak) && Double(samples.count) / Sound.rate < 0.2 && samples.last == 0)
    #expect(samples.firstIndex { abs(Int($0)) >= peak * 3 / 10 }! < 96)
    #expect(Recording.trimmed([0, 0], gain: 1) == [0])

    let clips = Recording.clips(Dictionary(uniqueKeysWithValues: Recording.names.map { ($0, samples) }))
    let packed = try #require(Clip.pack(clips))
    #expect(Clip.unpack(packed) == clips && Set(clips.keys) == Set(Clip.names))
    #expect(Clip.unpack(packed.dropLast(4)).isEmpty && Clip.pack([:]) == nil)

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = Library(folder: folder)
    #expect(!library.installed().contains(.cream) && library.installed().contains(.smooth) && library.clips(.cream).isEmpty)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sounds"), withIntermediateDirectories: true)
    try packed.write(to: folder.appendingPathComponent("Sounds/cream.clack"))
    #expect(library.installed().contains(.cream) && library.clips(.cream) == clips)
    try library.remove(.cream)
    #expect(!library.installed().contains(.cream))
}
