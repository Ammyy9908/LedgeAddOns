import AVFoundation
import ClackCore
import Foundation
import LedgeKit

// Clack: a keyboard sound for each key, in any app. Ledge listens and says only what kind of key it was; this program
// plays the sound. Core builds every surface.

/// Plays the clips, on a queue of its own so a press never waits for the page or a setting being saved.
final class Player: @unchecked Sendable {
    private let queue = DispatchQueue(label: "clack", qos: .userInteractive)
    private var engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private var clips: [String: AVAudioPCMBuffer] = [:]
    private var loaded: Sound?
    private var hands = Hands()
    private var saved = Saved()
    private var lastSound = DispatchTime.now(), lastLook: DispatchTime?
    private var music = false, headphones = false
    private var resting: DispatchSourceTimer?

    init() { build() }

    private func build() {
        engine = AVAudioEngine()
        players = []
        next = 0
        for _ in 0..<16 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
    }

    func use(_ saved: Saved) {
        queue.async { [self] in
            // A new engine for a new output: one that was given a device never goes back to following the Mac's.
            if saved.output != self.saved.output { rest(); build() }
            self.saved = saved
            lastLook = nil
            load(saved.sound)
        }
    }

    func press(_ press: KeyPress) {
        queue.async { [self] in
            guard let clip = hands.clip(for: press) else { return }
            look()
            if saved.sounds(press, musicPlaying: music, headphones: headphones) { play(clip) }
        }
    }

    /// A few keys of the chosen sound, however quiet the settings keep it.
    func sample() {
        for (step, name) in ["1", "5", "3", "space", "9", "return"].enumerated() {
            queue.asyncAfter(deadline: .now() + 0.05 + Double(step) * 0.12) { self.play("\(name).down") }
        }
    }

    func stop() { queue.sync { rest() } }

    private func load(_ sound: Sound) {
        guard loaded != sound else { return }
        loaded = sound
        clips = sound.clips().compactMapValues { buffer($0.map { Float($0) / 32768 }) }
    }

    /// Looks at the output and the music apps at most every two seconds, and only when a setting asks.
    private func look() {
        guard saved.quietWithMusic || saved.output == Output.headphonesOnly, lastLook.map({ DispatchTime.now() > $0 + 2 }) ?? true else { return }
        lastLook = .now()
        if saved.quietWithMusic { music = Output.musicPlaying() }
        if saved.output == Output.headphonesOnly { headphones = Output.headphones() }
    }

    private func play(_ name: String) {
        guard let clip = clips[name], saved.volume > 0, start() else { return }
        lastSound = .now()
        let player = players[next]
        next = (next + 1) % players.count
        player.volume = Float(saved.volume) * Float.random(in: 0.85...1)
        player.scheduleBuffer(saved.pitch > 0 ? shifted(clip) : clip, at: nil, options: .interrupts)
    }

    private func shifted(_ clip: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let samples = Clip.shifted(Array(UnsafeBufferPointer(start: clip.floatChannelData![0], count: Int(clip.frameLength))),
                                   speed: saved.speed(.random(in: -1...1)))
        return buffer(samples) ?? clip
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        buffer.frameLength = buffer.frameCapacity
        for (index, sample) in samples.enumerated() { buffer.floatChannelData![0][index] = sample }
        return buffer
    }

    /// The engine stops by itself when the output changes, such as headphones connecting, so this also restarts it there.
    private func start() -> Bool {
        if engine.isRunning { return true }
        chooseOutput()
        shrinkBuffer()
        do { try engine.start() } catch {
            AddOnSession.log("The sound output couldn't start", level: .error)
            return false
        }
        players.forEach { $0.play() }
        // An open output keeps the Mac awake, so close it once nobody has typed for a while.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 30, repeating: 5)
        timer.setEventHandler { [weak self] in if let self, DispatchTime.now() > self.lastSound + 30 { self.rest() } }
        timer.resume()
        resting?.cancel()
        resting = timer
        return true
    }

    /// The output picked in settings. One that's unplugged leaves the Mac's own.
    private func chooseOutput() {
        guard ![Output.system, Output.headphonesOnly].contains(saved.output), let unit = engine.outputNode.audioUnit,
              var device = Output.devices().first(where: { $0.uid == saved.output })?.id else { return }
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioDeviceID>.size))
    }

    private func rest() {
        resting?.cancel()
        resting = nil
        players.forEach { $0.stop() }
        engine.stop()
    }

    /// 128 frames rather than the usual 512, for this program only: about 8 ms sooner.
    private func shrinkBuffer() {
        guard let unit = engine.outputNode.audioUnit else { return }
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size), frames: UInt32 = 128
        AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
    }
}

actor Clack {
    private var model = ClackModel()
    private let player: Player

    init(player: Player) { self.player = player }

    func start() async {
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "clack") { model = ClackModel(saved: saved) }
        } catch { AddOnSession.log("Settings unavailable", level: .error) }
        player.use(model.saved)
        model.outputs = Output.devices()
        AddOnSession.show(shortcuts: [ClackModel.shortcut])
        await listen()
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model
        let sample = model.handle(event)
        if model.saved != before.saved {
            player.use(model.saved)
            if model.saved.on != before.saved.on || model.problem != nil { await listen() }
            do { try await LedgeHost.set(model.saved, forKey: "clack") } catch { AddOnSession.log("Couldn't save", level: .error) }
        }
        if sample != nil { player.sample() }
        if model != before { send() }
    }

    /// Accessibility may have been allowed since, or an output connected, so look again as a page opens.
    func opened() async {
        let before = model
        model.outputs = Output.devices()
        if model.problem != nil { await listen() }
        if model != before { send() }
    }

    private func listen() async {
        do {
            try await LedgeHost.watchKeyPresses(model.saved.on)
            model.problem = nil
        } catch { model.problem = String(describing: error) }
    }

    private func send() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(model.settingsPage())
    }
}

let player = Player()
let clack = Clack(player: player)
var handlers = AddOnHandlers()
handlers.activate = { await clack.start() }
handlers.deactivate = { player.stop() }
handlers.onEvent = { await clack.handle($0) }
handlers.onKeyPress = { player.press($0) }
handlers.onVisibilityChange = { if $0.isVisible(Surface.notchPage) || $0.isVisible(Surface.settingsPage) { await clack.opened() } }
exit(await AddOnSession.run(id: "clack", handlers: handlers))
