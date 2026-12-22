import Foundation

/// Follower counts of the accounts behind the models, kept on disk.
/// Hugging Face allows 500 requests per 5 minutes, so this asks only for accounts it needs, and only a limited number at a time.
struct Followers: Codable, Sendable {
    struct Entry: Codable, Sendable { var count: Int; var checked: Date }
    private(set) var accounts: [String: Entry] = [:]

    static let maxAge: TimeInterval = 14 * 86_400
    static let perRound = 150

    subscript(_ account: String) -> Int? { accounts[account]?.count }

    init(contentsOf url: URL) {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(Self.self, from: d) { self = f }
    }

    func save(to url: URL) {
        if let d = try? JSONEncoder().encode(self) { try? d.write(to: url, options: .atomic) }
    }

    /// The accounts to ask about next, in the given order: unknown ones first, then outdated ones.
    func due(_ wanted: [String], now: Date = .now) -> [String] {
        var once = Set<String>()
        let unique = wanted.filter { once.insert($0).inserted }
        let unknown = unique.filter { accounts[$0] == nil }
        let old = unique.filter { accounts[$0].map { now.timeIntervalSince($0.checked) > Self.maxAge } ?? false }
        return Array((unknown + old).prefix(Self.perRound))
    }

    mutating func add(_ counts: [String: Int], now: Date = .now) {
        for (a, n) in counts { accounts[a] = Entry(count: n, checked: now) }
    }

    /// Looks accounts up, eight at a time, and stops early when Hugging Face's limit comes close.
    static func fetch(_ names: [String], agent: String) async -> [String: Int] {
        var found: [String: Int] = [:]
        var rest = names[...]
        while !rest.isEmpty {
            let batch = rest.prefix(8)
            rest = rest.dropFirst(8)
            let answers = await withTaskGroup(of: (String, Answer).self) { group in
                for n in batch { group.addTask { (n, await lookUp(n, agent: agent)) } }
                var out: [(String, Answer)] = []
                for await a in group { out.append(a) }
                return out
            }
            for case (let n, .count(let c, _)) in answers { found[n] = c }
            let stop = answers.contains {
                switch $0.1 {
                case .count(_, let left): left < 100
                case .skip: false
                case .stop: true
                }
            }
            if stop { break }
        }
        return found
    }

    /// `skip`: only this account failed. `stop`: offline or over the limit, so asking on is pointless.
    private enum Answer: Sendable { case count(Int, left: Int), skip, stop }
    private struct Overview: Decodable { let numFollowers: Int? }

    /// An account is either a person or an organization, and the name doesn't tell which.
    private static func lookUp(_ name: String, agent: String) async -> Answer {
        var left = Int.max
        for kind in ["users", "organizations"] {
            guard let url = URL(string: "https://huggingface.co/api/\(kind)/\(name)/overview") else { return .count(0, left: left) }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.setValue(agent, forHTTPHeaderField: "User-Agent")
            guard let (data, r) = try? await URLSession.shared.data(for: req), let resp = r as? HTTPURLResponse else { return .stop }
            if let h = resp.value(forHTTPHeaderField: "RateLimit"), let m = h.firstMatch(of: /r=(\d+)/), let n = Int(m.1) { left = n }
            switch resp.statusCode {
            case 200:
                guard let o = try? JSONDecoder().decode(Overview.self, from: data) else { return .skip }
                return .count(o.numFollowers ?? 0, left: left)
            case 404: continue
            case 429: return .stop
            default: return .skip
            }
        }
        return .count(0, left: left) // neither: the account is gone
    }
}
