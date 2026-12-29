import Foundation
import LedgeKit

/// Something in the queue. Its sentences are in a file of their own.
public struct Item: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var count: Int
    /// How many characters it holds, for the time it takes.
    public var length: Int
    /// The sentence it's at.
    public var at = 0
    public var isFinished = false
}

/// What's kept between launches.
public struct Saved: Codable, Sendable, Equatable {
    public var items: [Item] = []
    public var current: String?
    /// Nil leaves the choice to Read Aloud.
    public var voice: String?
    public var speed = 1.0

    public init() {}
}

/// What the program does for the model.
public enum Effect: Equatable, Sendable {
    /// Load the item's sentences, then ask Ledge to read what `speech(for:)` gives.
    case read(String)
    case command(Speech.Command)
    /// Forget the item's sentences.
    case forget([String])
    case add(String)
    case voices(VoiceTranscribe.ModelAction)
}

public struct ReaderModel: Sendable {
    public static let maximumItems = 20
    public static let speeds = [0.8, 1, 1.2, 1.5, 2]

    enum Screen: Equatable { case queue, player }

    public var saved = Saved()
    public var status = Speech.Status()
    /// The saved queue couldn't be read, so nothing is written over it.
    public var isLocked = false

    var screen = Screen.queue
    /// The sentences of `loadedItem`.
    var sentences: [String] = []
    var loadedItem: String?
    var isPlaying = false
    /// Ledge has been asked to read and hasn't begun.
    var isStarting = false
    /// Ledge holds the current item, so it can be paused, resumed and moved through.
    var isHeld = false
    var draft = ""
    /// A new field each time, as Ledge keeps the typed text for as long as the field is the same one.
    var entry = 0
    var notice: String?

    public init() {}

    var entryID: String { "entry-\(entry)" }
    var current: Item? { saved.items.first { $0.id == saved.current } }
    /// Whether the text on the page is the current item's.
    var isLoaded: Bool { loadedItem != nil && loadedItem == saved.current }

    public mutating func say(_ text: String?) { notice = text }

    // MARK: The queue

    /// Adds a text, and reads it when nothing else is being read.
    public mutating func add(_ id: String, _ reading: Reading) -> [Effect] {
        var effects: [Effect] = []
        if saved.items.count >= Self.maximumItems {
            // Makes room by dropping the oldest one that's been heard. Refused before this when there's none.
            guard let index = saved.items.firstIndex(where: { $0.isFinished && $0.id != saved.current }) else { return [.forget([id])] }
            effects.append(.forget([saved.items.remove(at: index).id]))
        }
        saved.items.append(Item(id: id, title: reading.title, count: reading.sentences.count,
                                length: reading.sentences.reduce(0) { $0 + $1.count }))
        notice = nil
        if isPlaying || isStarting { notice = "Added" } else { effects += play(id) }
        return effects
    }

    public var isFull: Bool { saved.items.count >= Self.maximumItems && !saved.items.contains { $0.isFinished && $0.id != saved.current } }

    mutating func play(_ id: String) -> [Effect] {
        guard let index = saved.items.firstIndex(where: { $0.id == id }) else { return [] }
        if saved.items[index].isFinished { (saved.items[index].isFinished, saved.items[index].at) = (false, 0) }
        (saved.current, screen, notice) = (id, .player, nil)
        (isPlaying, isHeld, isStarting) = (false, false, true)
        return [.read(id)]
    }

    /// What Ledge is asked to read, once the item's sentences are here.
    public mutating func speech(for id: String, _ text: [String]) -> Speech? {
        load(id, text)
        guard isStarting, let item = current, item.id == id, !text.isEmpty else { return nil }
        return Speech(id: id, sentences: text, start: min(item.at, text.count - 1), voice: voice, speed: saved.speed)
    }

    /// Shows an item's text without reading it, as after a restart.
    public mutating func load(_ id: String, _ text: [String]) { (sentences, loadedItem) = (text, id) }

    public mutating func couldntRead(_ why: String) { (isStarting, isPlaying, isHeld, notice) = (false, false, false, why) }

    private mutating func remove(_ ids: [String]) -> [Effect] {
        var effects: [Effect] = [.forget(ids)]
        if let current = saved.current, ids.contains(current) {
            if isHeld || isStarting { effects.append(.command(.stop)) }
            (saved.current, isPlaying, isStarting, isHeld, screen) = (nil, false, false, false, .queue)
        }
        saved.items.removeAll { ids.contains($0.id) }
        return effects
    }

    /// The next one down that hasn't been heard, or the first.
    var next: Item? {
        let index = saved.items.firstIndex { $0.id == saved.current } ?? -1
        return (saved.items.dropFirst(index + 1) + saved.items.prefix(max(index, 0))).first { !$0.isFinished }
    }

    // MARK: What Ledge says

    public mutating func heard(_ event: Speech.Event) -> [Effect] {
        guard event.id == saved.current, let index = saved.items.firstIndex(where: { $0.id == event.id }) else { return [] }
        isStarting = false
        saved.items[index].at = min(max(event.sentence, 0), saved.items[index].count - 1)
        switch event.state {
        case .speaking: (isPlaying, isHeld, notice) = (true, true, nil)
        case .paused: (isPlaying, isHeld) = (false, true)
        case .stopped: (isPlaying, isHeld) = (false, false)
        case .failed: couldntRead(event.problem ?? "Ledge couldn't read that")
        case .finished:
            (isPlaying, isHeld) = (false, false)
            (saved.items[index].isFinished, saved.items[index].at) = (true, 0)
            if let next {
                // Stays on the list if that's what the person is looking at.
                let shown = screen
                defer { screen = shown }
                return play(next.id)
            }
        }
        return []
    }

    // MARK: Presses

    public mutating func handle(_ event: SurfaceEvent) -> [Effect] {
        if case .edited(let text) = event.action, event.control == entryID { draft = text; return [] }
        if case .ended(let text) = event.action, event.control == entryID { draft = text; return [] }
        if case .picked(let value) = event.action, event.control == "voice" {
            saved.voice = value == "auto" ? nil : value
            return revoice()
        }
        if case .picked(let value) = event.action, event.control == "speed", let speed = Double(value) { return setSpeed(speed) }
        guard event.action == .pressed else { return [] }
        switch event.control {
        case "add", entryID: return submit()
        case "queue": return event.item.map { $0 == "drop" ? [] : open($0) } ?? []
        case PageScreen.backControl: (screen, notice) = (.queue, nil)
        case "playing": screen = current == nil ? .queue : .player
        case "toggle": return toggle()
        case "earlier": return jump(-1)
        case "later": return jump(1)
        case "skip": return next.map { play($0.id) } ?? []
        case "again": return current?.isFinished == false ? jump(-(current?.at ?? 0)) : toggle()
        case "delete": return saved.current.map { remove([$0]) } ?? []
        case "clear": return remove(saved.items.map(\.id))
        case "voice-download": return [.voices(.download)]
        case "voice-delete": return [.voices(.delete)] + revoice()
        case let control where control.hasPrefix("speed:"): return Double(control.dropFirst(6)).map { setSpeed($0) } ?? []
        default: break
        }
        return []
    }

    private mutating func submit() -> [Effect] {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        if isFull { notice = "The queue is full"; return [] }
        draft = ""
        entry += 1
        return [.add(text)]
    }

    /// The one that's on opens as it is; another starts.
    private mutating func open(_ id: String) -> [Effect] {
        guard id == saved.current, current?.isFinished == false else { return play(id) }
        screen = .player
        return []
    }

    private mutating func toggle() -> [Effect] {
        guard let item = current else { return next.map { play($0.id) } ?? [] }
        if isStarting {
            isStarting = false
            return [.command(.stop)]
        }
        if isPlaying { return [.command(.pause)] }
        return isHeld ? [.command(.resume)] : play(item.id)
    }

    private mutating func jump(_ by: Int) -> [Effect] {
        guard let index = saved.items.firstIndex(where: { $0.id == saved.current }) else { return [] }
        let to = min(max(saved.items[index].at + by, 0), saved.items[index].count - 1)
        guard to != saved.items[index].at || by < 0 else { return [] }
        saved.items[index].at = to
        saved.items[index].isFinished = false
        return isHeld ? [.command(.jump(to))] : []
    }

    private mutating func setSpeed(_ speed: Double) -> [Effect] {
        guard Speech.speeds.contains(speed) else { return [] }
        saved.speed = speed
        return isHeld ? [.command(.speed(speed))] : []
    }

    /// Starts the sentence over in the new voice, or uses it when resumed.
    private mutating func revoice() -> [Effect] {
        if isPlaying || isStarting, let current {
            isStarting = true
            return [.read(current.id)]
        }
        isHeld = false
        return []
    }

    // MARK: Voice and time

    var hasNatural: Bool { status.model?.state == .ready }

    /// The voice chosen, while it can be used.
    var voice: String? {
        if let voice = saved.voice, status.voices.contains(where: { $0.id == voice && (!$0.isNatural || hasNatural) }) { return voice }
        return hasNatural ? status.voices.first(where: \.isNatural)?.id : nil
    }

    /// About how long is left. Voices say around 15 characters a second.
    func left(_ item: Item) -> TimeInterval {
        Double(item.length) * (1 - Double(item.at) / Double(max(item.count, 1))) / 15 / saved.speed
    }

    static func minutes(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 2 { return seconds < 60 ? "<1 min" : "1 min" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) hr" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min")
    }
}
