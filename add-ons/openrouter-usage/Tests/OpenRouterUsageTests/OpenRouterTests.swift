import Foundation
import Testing
@testable import OpenRouterUsageCore

/// The fields OpenRouter's API reference lists for a key, with the ones this add-on doesn't read left out.
func keyJSON(_ name: String? = nil, hash: String? = nil, today: Double = 1, month: Double = 10, limit: Double? = nil, left: Double? = nil,
             reset: String? = nil, management: Bool? = nil, disabled: Bool = false) -> [String: Any] {
    ["name": name ?? NSNull(), "hash": hash ?? NSNull(), "label": "sk-or-v1-0e6...1c96", "disabled": disabled,
     "is_management_key": management ?? NSNull(), "limit": limit ?? NSNull(), "limit_remaining": left ?? NSNull(),
     "limit_reset": reset ?? NSNull(), "usage": month * 2, "usage_daily": today, "usage_weekly": 5, "usage_monthly": month]
}

/// Answers by path, as OpenRouter would, and remembers what was asked.
final class Server: @unchecked Sendable {
    var answers: [String: (Int, Any, [String: String])] = [:]
    var asked: [URLRequest] = []

    init(key: [String: Any], credits: (Int, Any)? = nil, keys: [[String: Any]] = []) {
        answers["/api/v1/key"] = (200, ["data": key], [:])
        let forbidden: (Int, Any) = (403, ["error": ["code": 403, "message": "Only management keys can perform this operation"]])
        let (status, body) = credits ?? forbidden
        answers["/api/v1/credits"] = (status, body, [:])
        answers["/api/v1/keys"] = (200, ["data": keys], [:])
    }

    var openRouter: OpenRouter {
        OpenRouter { [self] request in
            asked.append(request)
            let url = request.url!
            var (status, body, headers) = answers[url.path]!
            if url.path == "/api/v1/keys", status == 200, let all = (body as? [String: Any])?["data"] as? [[String: Any]] {
                let offset = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "offset" }!.value!)!
                body = ["data": Array(all.dropFirst(offset).prefix(100))]
            }
            return (try JSONSerialization.data(withJSONObject: body), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
    }
}

var bought150: (Int, Any) { (200, ["data": ["total_credits": 150, "total_usage": 62.38]]) }

@Test func managementKeyReadsCreditsAndAddsUpEveryKey() async throws {
    let server = Server(key: keyJSON(management: true), credits: bought150,
                        keys: [keyJSON("small", hash: "a", month: 2), keyJSON("big", hash: "b", month: 30, disabled: true)])
    let account = try await server.openRouter.account(key: "secret")
    #expect(abs(account.credits!.left - 87.62) < 0.001)
    #expect(account.keys?.map(\.title) == ["big", "small"])
    #expect(account.spend == Spend(today: 2, week: 10, month: 32, total: 64))
    #expect(server.asked.allSatisfy { $0.httpMethod == "GET" && $0.url?.host() == "openrouter.ai" && $0.url?.scheme == "https" })
    #expect(server.asked.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer secret" })
}

@Test func regularKeyShowsItselfWithoutAskingForOthers() async throws {
    let server = Server(key: keyJSON(limit: 100, left: 74.5, reset: "monthly", management: false))
    let account = try await server.openRouter.account(key: "k")
    #expect(account.credits == nil)
    #expect(account.keys == nil)
    #expect(account.spend.month == 10)
    #expect(!server.asked.contains { $0.url?.path == "/api/v1/keys" })
}

@Test func everyPageOfKeysIsRead() async throws {
    let server = Server(key: keyJSON(management: true), keys: (0..<230).map { keyJSON("k\($0)", hash: "\($0)", today: 0.5) })
    let account = try await server.openRouter.account(key: "k")
    #expect(account.keys?.count == 230)
    #expect(account.spend.today == 115)
}

@Test func failuresAreTold() async throws {
    func failure(_ status: Int, headers: [String: String] = [:], body: Any = ["error": ["code": 0, "message": "User not found."]]) async -> Failure? {
        let server = Server(key: [:])
        server.answers["/api/v1/key"] = (status, body, headers)
        do { _ = try await server.openRouter.account(key: "k"); return nil } catch { return error as? Failure }
    }
    #expect(await failure(401) == .badKey)
    #expect(await failure(403) == .notAllowed)
    #expect(await failure(502) == .unavailable)
    #expect(await failure(200, body: ["data": ["label": "x"]]) == .unreadable)
    guard case .limited(let until) = await failure(429, headers: ["Retry-After": "30"]) else { Issue.record("not limited"); return }
    #expect((25...31).contains(until.timeIntervalSinceNow))

    let offline = OpenRouter { _ in throw URLError(.notConnectedToInternet) }
    await #expect(throws: Failure.offline) { try await offline.account(key: "k") }
}

@Test func aLimitOnCreditsIsNotMistakenForAMissingPermission() async throws {
    let server = Server(key: keyJSON(management: true), credits: (429, [:] as [String: Any]))
    await #expect(throws: Failure.self) { try await server.openRouter.account(key: "k") }
}
