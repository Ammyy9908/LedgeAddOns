import Foundation
import LedgeKit

/// What's saved in Ledge's settings. The API key never is: it's in the Keychain.
public struct Saved: Codable, Sendable, Equatable {
    public var refreshMinutes = 5
    /// The hash OpenRouter gives the key the widget shows; nil is all keys.
    public var shownKey: String?
    public init() {}
}

/// Everything the surfaces show, built from the last answers and what the person did.
public struct UsageModel: Sendable {
    public static let refreshChoices = [1, 5, 15, 60]
    public static let creditsPage = URL(string: "https://openrouter.ai/settings/credits")!

    public var saved: Saved
    public var hasKey = false
    public var isReading = false
    public var account: Account?
    public var failure: Failure?
    /// Something that went wrong on this Mac, like settings that couldn't be saved.
    public var problem: String?
    /// The hash of the key open on the page.
    var openKey: String?
    private var askedAt: Date?

    public init(saved: Saved = Saved()) { self.saved = saved }

    // MARK: What the person did

    /// What to do outside the model.
    public enum Effect: Equatable, Sendable {
        case refresh, saveKey(String), removeKey, open(URL), openSettings
    }

    public mutating func handle(_ event: SurfaceEvent) -> Effect? {
        switch (event.control, event.action) {
        case ("refresh", .pressed): return .refresh
        case ("credits", .pressed): return .open(Self.creditsPage)
        case ("set-up", .pressed): return .openSettings
        case ("keys", .pressed): openKey = event.item
        case (PageScreen.backControl, .pressed): openKey = nil
        case ("show", .pressed): saved.shownKey = saved.shownKey == openKey ? nil : openKey
        case ("every", .picked(let value)):
            if let minutes = Int(value), Self.refreshChoices.contains(minutes) { saved.refreshMinutes = minutes }
        case ("key", .edited(let text)):
            let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return nil }
            guard key.allSatisfy({ $0.isASCII && !$0.isWhitespace && !$0.isNewline }) else {
                problem = "That isn't an API key. Copy it again from OpenRouter."
                return nil
            }
            return .saveKey(key)
        case ("remove", .pressed): return .removeKey
        default: break
        }
        return nil
    }

    // MARK: Reading

    /// Forgets what the last key showed, for a new key or none.
    public mutating func keyChanged(hasKey: Bool) {
        self.hasKey = hasKey
        account = nil
        failure = nil
        problem = nil
        openKey = nil
        askedAt = nil
        isReading = false
        saved.shownKey = nil
    }

    /// When to read again while someone is looking; nil without a key or while reading.
    public func nextRead(now: Date) -> Date? {
        guard hasKey, !isReading else { return nil }
        let due = askedAt?.addingTimeInterval(TimeInterval(saved.refreshMinutes * 60)) ?? now
        if case .limited(let until) = failure { return max(due, until) }
        return due
    }

    /// Whether to read right now: yes when asked by hand, unless OpenRouter said to wait.
    public func mayRead(now: Date) -> Bool {
        guard hasKey, !isReading else { return false }
        if case .limited(let until) = failure { return now >= until }
        return true
    }

    public mutating func startedReading(now: Date) {
        isReading = true
        askedAt = now
    }

    public mutating func finishedReading(_ result: Result<Account, Failure>) {
        isReading = false
        switch result {
        case .success(let account):
            self.account = account
            failure = nil
            // A deleted key can't stay open or on the widget.
            if key(openKey) == nil { openKey = nil }
            if account.keys != nil, key(saved.shownKey) == nil { saved.shownKey = nil }
        case .failure(let failure):
            self.failure = failure
            // Old numbers stay up through a lost connection, but not once the key stops working.
            if failure == .badKey { account = nil }
        }
    }

    func key(_ hash: String?) -> APIKey? {
        hash.flatMap { hash in account?.keys?.first { $0.hash == hash } }
    }
}
