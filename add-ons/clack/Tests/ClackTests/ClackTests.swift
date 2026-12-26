import CoreAudio
import Foundation
import LedgeKit
import Testing
@testable import ClackCore

private func event(_ control: String, _ action: SurfaceEvent.Action, item: String? = nil) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.notchPage, control: control, action: action, item: item)
}

@Test func everyKeyboardHasEveryClip() {
    for sound in Sound.allCases {
        let clips = sound.clips()
        #expect(Set(clips.keys) == Set(Clip.names))
        for (name, samples) in clips {
            let peak = samples.map { abs(Int($0)) }.max() ?? 0
            #expect((500...32_000).contains(peak), "\(sound) \(name)")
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
    #expect(model.handle(event("sounds", .pressed, item: "clicky")) == .clicky)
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
    saved.headphonesOnly = true
    #expect(!saved.sounds(down, musicPlaying: false, headphones: false) && saved.sounds(down, musicPlaying: false, headphones: true))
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
