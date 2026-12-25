import Foundation

/// Tokens of one kind of request, as the API bills them.
public struct Tokens: Codable, Sendable, Equatable {
    /// Read fresh: neither from the cache nor written to it.
    var input = 0
    var output = 0
    var cacheRead = 0
    /// Written to the cache for minutes (Claude's 5, OpenAI's 30), and for an hour.
    var cacheWrite = 0
    var cacheWriteLong = 0
    var searches = 0

    var total: Int { input + output + cacheRead + cacheWrite + cacheWriteLong }

    static func += (a: inout Tokens, b: Tokens) {
        a.input += b.input
        a.output += b.output
        a.cacheRead += b.cacheRead
        a.cacheWrite += b.cacheWrite
        a.cacheWriteLong += b.cacheWriteLong
        a.searches += b.searches
    }
}

/// What a request's price depends on, saved as "claude-opus-5-5" or "claude-opus-5-5|fast|long|us". The ledger keeps
/// tokens per rate rather than dollars, so a model this version can't price is priced once an update can.
struct Rate: Hashable {
    var model: String
    var fast = false
    /// The prompt was over the length where the model costs more.
    var long = false
    var us = false

    init(model: String, fast: Bool = false, us: Bool = false, prompt: Int = 0) {
        self.model = Self.clean(model)
        self.fast = fast
        self.us = us
        long = Price.of(self.model)?.longAbove.map { prompt > $0 } ?? false
    }

    init(key: String) {
        let parts = key.split(separator: "|")
        model = parts.first.map(String.init) ?? ""
        fast = parts.dropFirst().contains("fast")
        long = parts.dropFirst().contains("long")
        us = parts.dropFirst().contains("us")
    }

    var key: String { model + (fast ? "|fast" : "") + (long ? "|long" : "") + (us ? "|us" : "") }

    /// "claude-opus-4-5-20251101" and "us.anthropic.claude-opus-4-5[1m]" are both "claude-opus-4-5".
    static func clean(_ model: String) -> String {
        var name = model.lowercased()
        if let claude = name.range(of: "claude-") { name = String(name[claude.lowerBound...]) }
        name = name.replacing(/\[.*\]$/, with: "").replacing(/-20\d{6}.*$/, with: "").replacing(/-20\d\d-\d\d-\d\d$/, with: "")
        return name
    }

    func cost(_ tokens: Tokens) -> Double? {
        guard let price = Price.of(model) else { return nil }
        let into = price.input * (long ? price.longInput : 1), out = price.output * (long ? price.longOutput : 1)
        let read = price.cacheRead * (long ? price.longInput : 1)
        let perMillion = Double(tokens.input) * into + Double(tokens.output) * out + Double(tokens.cacheRead) * read
            + Double(tokens.cacheWrite) * into * 1.25 + Double(tokens.cacheWriteLong) * into * 2
        return perMillion / 1_000_000 * (fast ? 2 : 1) * (us ? 1.1 : 1) + Double(tokens.searches) * 0.01
    }

    /// "Opus 5.5", "GPT-6 Astra".
    var name: String {
        if model.hasPrefix("claude-") {
            let parts = model.dropFirst("claude-".count).split(separator: "-")
            let words = parts.filter { Int($0) == nil }.map(\.capitalized), numbers = parts.filter { Int($0) != nil }
            return (words + (numbers.isEmpty ? [] : [numbers.joined(separator: ".")])).joined(separator: " ")
        }
        guard model.hasPrefix("gpt-") else { return model }
        let parts = model.split(separator: "-")
        return "GPT-" + parts.dropFirst().prefix(1).joined() + parts.dropFirst(2).map { " " + $0.capitalized }.joined()
    }
}

/// Dollars per million tokens: list prices of the Claude and OpenAI APIs, read from their pricing pages on
/// December 25, 2026. A model that isn't here is shown as not priced, never as free.
struct Price {
    var input: Double
    var output: Double
    var cacheRead: Double
    /// Longer prompts cost this many times more.
    var longAbove: Int?
    var longInput = 1.0
    var longOutput = 1.0

    private static func gpt(_ input: Double, _ output: Double, _ cacheRead: Double) -> Price {
        Price(input: input, output: output, cacheRead: cacheRead, longAbove: 272_000, longInput: 2, longOutput: 1.5)
    }

    static func of(_ model: String) -> Price? { all[model] }

    private static let all: [String: Price] = [
        "claude-fable-5-2": Price(input: 8, output: 40, cacheRead: 0.2),
        "claude-mythos-5-2": Price(input: 8, output: 40, cacheRead: 0.2),
        "claude-fable-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-mythos-5-1": Price(input: 10, output: 50, cacheRead: 0.25),
        "claude-fable-5": Price(input: 10, output: 50, cacheRead: 1),
        "claude-mythos-5": Price(input: 10, output: 50, cacheRead: 1),
        "claude-opus-5-6": Price(input: 4, output: 20, cacheRead: 0.2),
        "claude-opus-5-5": Price(input: 4, output: 20, cacheRead: 0.2),
        "claude-opus-5": Price(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-8": Price(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-7": Price(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-6": Price(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-5": Price(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-1": Price(input: 15, output: 75, cacheRead: 1.5),
        "claude-opus-4": Price(input: 15, output: 75, cacheRead: 1.5),
        "claude-sonnet-5-6": Price(input: 2, output: 10, cacheRead: 0.1),
        "claude-sonnet-5-5": Price(input: 2, output: 10, cacheRead: 0.1),
        "claude-sonnet-5": Price(input: 2, output: 10, cacheRead: 0.2),
        "claude-sonnet-4-6": Price(input: 3, output: 15, cacheRead: 0.3),
        "claude-sonnet-4-5": Price(input: 3, output: 15, cacheRead: 0.3),
        "claude-sonnet-4": Price(input: 3, output: 15, cacheRead: 0.3),
        "claude-haiku-5-5": Price(input: 0.1, output: 0.5, cacheRead: 0.01, longAbove: 100_000, longInput: 5, longOutput: 5),
        "claude-haiku-4-5": Price(input: 1, output: 5, cacheRead: 0.1),
        "gpt-6.3-astra": gpt(8, 40, 0.4),
        "gpt-6.2-astra": gpt(8, 40, 0.4),
        "gpt-6-astra": gpt(10, 50, 1),
        "gpt-6.2-sol": gpt(2, 10, 0.1),
        "gpt-6.1-sol": gpt(2, 10, 0.1),
        "gpt-6-sol": gpt(2, 10, 0.2),
        "gpt-6.1-terra": gpt(1, 5, 0.05),
        "gpt-6-luna": gpt(0.1, 0.5, 0.01),
    ]
}
