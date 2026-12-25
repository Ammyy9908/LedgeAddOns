import Foundation

/// What a key spent, in US dollars. OpenRouter's day, week (from Monday) and month start at midnight UTC.
public struct Spend: Equatable, Sendable {
    public var today = 0.0, week = 0.0, month = 0.0, total = 0.0

    static func + (a: Spend, b: Spend) -> Spend {
        Spend(today: a.today + b.today, week: a.week + b.week, month: a.month + b.month, total: a.total + b.total)
    }
}

/// An API key as `GET /key` (the one asking) and `GET /keys` (each key in the workspace) describe it.
public struct APIKey: Decodable, Equatable, Sendable {
    public var hash: String?
    public var name: String?
    public var label: String
    public var disabled: Bool?
    public var isManagement: Bool?
    /// The key's own spending limit, in the window `limitReset` names; nil when it has none.
    public var limit: Double?
    public var limitRemaining: Double?
    public var limitReset: String?
    public var spend: Spend

    private enum CodingKeys: String, CodingKey {
        case hash, name, label, disabled, limit, usage
        case isManagement = "is_management_key"
        case limitRemaining = "limit_remaining"
        case limitReset = "limit_reset"
        case today = "usage_daily", week = "usage_weekly", month = "usage_monthly"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = try c.decodeIfPresent(String.self, forKey: .hash)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        label = try c.decode(String.self, forKey: .label)
        disabled = try c.decodeIfPresent(Bool.self, forKey: .disabled)
        isManagement = try c.decodeIfPresent(Bool.self, forKey: .isManagement)
        limit = try c.decodeIfPresent(Double.self, forKey: .limit)
        limitRemaining = try c.decodeIfPresent(Double.self, forKey: .limitRemaining)
        limitReset = try c.decodeIfPresent(String.self, forKey: .limitReset)
        spend = Spend(today: try c.decode(Double.self, forKey: .today), week: try c.decode(Double.self, forKey: .week),
                      month: try c.decode(Double.self, forKey: .month), total: try c.decode(Double.self, forKey: .usage))
    }

    /// Its name, or OpenRouter's shortened label when it has none, short enough for a page's title.
    public var title: String { String((name.flatMap { $0.isEmpty ? nil : $0 } ?? label).prefix(60)) }
}

/// The account's credits, from `GET /credits`. One credit is one US dollar.
public struct Credits: Decodable, Equatable, Sendable {
    public var bought: Double
    public var used: Double
    public var left: Double { bought - used }

    private enum CodingKeys: String, CodingKey { case bought = "total_credits", used = "total_usage" }
}

/// Everything read in one refresh.
public struct Account: Equatable, Sendable {
    /// The key the person added.
    public var key: APIKey
    /// Nil when the key isn't allowed to read them.
    public var credits: Credits?
    /// The keys in the management key's workspace, most spent this month first; nil when the key can't list them.
    public var keys: [APIKey]?
    public var readAt: Date

    /// What all the listed keys spent, or the added key alone.
    public var spend: Spend { keys.map { $0.reduce(Spend()) { $0 + $1.spend } } ?? key.spend }
}

public enum Failure: Error, Equatable, Sendable {
    case badKey, notAllowed, offline, limited(until: Date), unavailable, unreadable, keychain
}

/// Reads an account from OpenRouter with the person's key: three GETs that change nothing.
public struct OpenRouter: Sendable {
    public typealias Send = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    static let base = "https://openrouter.ai/api/v1/"
    static let pageSize = 100

    private let send: Send
    public init(send: @escaping Send) { self.send = send }

    public func account(key: String) async throws -> Account {
        let own = try await get("key", key, as: APIKey.self)
        let credits = try await ifAllowed { try await get("credits", key, as: Credits.self) }
        let keys = own.isManagement == true ? try await ifAllowed { try await list(key) } : nil
        return Account(key: own, credits: credits, keys: keys?.sorted { $0.spend.month > $1.spend.month }, readAt: Date())
    }

    /// Disabled and expired keys are asked for too: what they spent this month still counts.
    private func list(_ key: String) async throws -> [APIKey] {
        var keys: [APIKey] = []
        // shortcut: reads at most 5,000 keys; past that the totals would miss some, so page further then.
        for offset in stride(from: 0, to: 5_000, by: Self.pageSize) {
            let page = try await get("keys?include_disabled=true&include_expired=true&offset=\(offset)", key, as: [APIKey].self)
            keys += page
            if page.count < Self.pageSize { break }
        }
        return keys
    }

    /// Nil for what this kind of key may not read.
    private func ifAllowed<Value>(_ read: () async throws -> Value) async throws -> Value? {
        do { return try await read() } catch Failure.notAllowed { return nil }
    }

    private struct Envelope<Value: Decodable>: Decodable { var data: Value }

    private func get<Value: Decodable>(_ path: String, _ key: String, as type: Value.Type) async throws -> Value {
        var request = URLRequest(url: URL(string: Self.base + path)!, timeoutInterval: 20)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await send(request) } catch let error as URLError where error.code != .cancelled { throw Failure.offline }
        switch response.statusCode {
        case 200: break
        case 401: throw Failure.badKey
        case 403: throw Failure.notAllowed
        case 429:
            let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            throw Failure.limited(until: Date().addingTimeInterval(min(max(wait, 1), 3600)))
        default: throw Failure.unavailable
        }
        guard let value = try? JSONDecoder().decode(Envelope<Value>.self, from: data).data else { throw Failure.unreadable }
        return value
    }
}
