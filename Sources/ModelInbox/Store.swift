import AppKit
import Observation

private var D: UserDefaults { .standard }

enum SortOrder: String, CaseIterable, Identifiable {
    case trending = "Trending", newest = "Newest", likes = "Most liked"
    var id: String { rawValue }
}

@MainActor @Observable
final class Store {
    private(set) var items: [Item] = []
    private(set) var loading = false
    private(set) var error: String?
    /// Why notifications couldn't be turned on, if they couldn't.
    private(set) var permissionIssue: Notifier.Permission?
    /// First launch: the app's own question, shown before macOS asks, because macOS asks only once.
    private(set) var offerNotify = false
    private(set) var lastUpdated: Date?

    // Filter settings, remembered between launches.
    var category: Category? { didSet { D.set(category?.rawValue ?? "all", forKey: "category") } }
    var sort: SortOrder { didSet { D.set(sort.rawValue, forKey: "sort") } }
    var commercialOnly: Bool { didSet { D.set(commercialOnly, forKey: "commercialOnly") } }
    var macReadyOnly: Bool { didSet { D.set(macReadyOnly, forKey: "macReadyOnly") } }
    var includeVariants: Bool { didSet { D.set(includeVariants, forKey: "includeVariants"); updateBadge() } }
    var unreadOnly: Bool { didSet { D.set(unreadOnly, forKey: "unreadOnly") } }
    /// Notify about newly released models that match the current filters.
    var notify: Bool { didSet { D.set(notify, forKey: "notify") } }
    var search = ""
    let minLikes = 5

    /// Read state, like email: a new release is unread until opened or marked read.
    /// Models released more than a week before the first launch start out read.
    private var seen: Set<String>
    private var keptUnread: Set<String>
    private let unreadSince: Date

    private static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "Model Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static var cacheURL: URL { dir.appendingPathComponent("cache.json") }

    init() {
        category = Category(rawValue: D.string(forKey: "category") ?? "")
        sort = SortOrder(rawValue: D.string(forKey: "sort") ?? "") ?? .trending
        commercialOnly = D.bool(forKey: "commercialOnly")
        macReadyOnly = D.bool(forKey: "macReadyOnly")
        includeVariants = D.bool(forKey: "includeVariants")
        unreadOnly = D.bool(forKey: "unreadOnly")
        notify = D.bool(forKey: "notify")
        seen = Set(D.stringArray(forKey: "seen") ?? [])
        keptUnread = Set(D.stringArray(forKey: "keptUnread") ?? [])
        unreadSince = D.object(forKey: "unreadSince") as? Date ?? Date().addingTimeInterval(-7 * 86_400)
        D.set(unreadSince, forKey: "unreadSince")
        loadCache()
        updateBadge()
        // Keeps running while the app is open, even with the window closed.
        Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshIfStale()
                try? await Task.sleep(for: .seconds(30 * 60))
            }
        }
    }

    /// Asks about notifications once, unless macOS already has an answer.
    func offerNotifyOnFirstLaunch() async {
        guard !D.bool(forKey: "offeredNotify"), await Notifier.shared.permission() == .unanswered else { return }
        try? await Task.sleep(for: .seconds(1))
        offerNotify = true
    }

    func answerOffer(_ yes: Bool) async {
        D.set(true, forKey: "offeredNotify")
        offerNotify = false
        if yes { await setNotify(true) }
    }

    /// Turns notifications on (asking macOS for permission first) or off.
    func setNotify(_ on: Bool) async {
        permissionIssue = nil
        offerNotify = false
        D.set(true, forKey: "offeredNotify")
        guard on else { notify = false; return }
        if await Notifier.shared.permission() == .unanswered { permissionIssue = .unanswered }
        finishNotify(await Notifier.shared.requestPermission())
    }

    /// Back from System Settings: picks up notifications having been allowed or blocked there.
    func recheckPermission() async {
        guard notify || permissionIssue == .denied else { return }
        let now = await Notifier.shared.permission()
        if now != .unanswered { finishNotify(now) }
    }

    private func finishNotify(_ answer: Notifier.Permission) {
        notify = answer == .granted
        permissionIssue = answer == .denied ? .denied : nil
        if answer == .unanswered {
            // macOS couldn't ask at all, for example because the app runs from a disk image or a temporary folder.
            D.set(false, forKey: "offeredNotify")
            error = "Move the app to Applications to get notifications"
        }
    }

    private func updateBadge() {
        let n = unreadCount
        NSApp?.dockTile.badgeLabel = n > 0 ? "\(n)" : nil
    }

    // MARK: Filtering (pure, on precomputed items: instant)

    /// Items passing every filter except category.
    private var filtered: [Item] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return items.filter { passesFilters($0) && (q.isEmpty || $0.searchKey.contains(q)) }
    }

    private func passesFilters(_ m: Item) -> Bool {
        m.likes >= minLikes
            && (includeVariants || !m.isVariant)
            && (!commercialOnly || m.license.allowsCommercial)
            && (!macReadyOnly || m.macReady)
    }

    struct Snapshot {
        var feed: [Item] = []
        var counts: [Category?: Int] = [:]
        var newCounts: [Category?: Int] = [:]
    }

    /// Everything the UI needs, computed in one pass.
    var snapshot: Snapshot {
        let base = filtered
        var s = Snapshot()
        for m in base {
            s.counts[m.category, default: 0] += 1
            s.counts[nil, default: 0] += 1
            if isNew(m) {
                s.newCounts[m.category, default: 0] += 1
                s.newCounts[nil, default: 0] += 1
            }
        }
        let inCat = base.filter { (category == nil || $0.category == category) && (!unreadOnly || isNew($0)) }
        s.feed = inCat.sorted { a, b in
            switch sort {
            case .trending: a.trending != b.trending ? a.trending > b.trending : a.likes > b.likes
            case .newest: a.created > b.created
            case .likes: a.likes > b.likes
            }
        }
        return s
    }

    func isNew(_ m: Item) -> Bool { !seen.contains(m.id) && (m.created > unreadSince || keptUnread.contains(m.id)) }
    /// For the Dock badge. Leaves out what the feed hides by default: few likes and, unless shown, variants.
    var unreadCount: Int {
        items.lazy.filter { $0.likes >= self.minLikes && (self.includeVariants || !$0.isVariant) && self.isNew($0) }.count
    }

    func setRead(_ m: Item, _ read: Bool) {
        if read { seen.insert(m.id); keptUnread.remove(m.id) } else { seen.remove(m.id); keptUnread.insert(m.id) }
        saveSeen()
    }

    func markAllSeen() {
        // Not the ones still below the like minimum: they should show up as unread once they pass it.
        seen.formUnion(items.lazy.filter { $0.likes >= self.minLikes && self.isNew($0) }.map(\.id))
        keptUnread = []
        saveSeen()
    }

    private func saveSeen() {
        D.set(Array(seen), forKey: "seen")
        D.set(Array(keptUnread), forKey: "keptUnread")
        updateBadge()
    }

    // MARK: Loading

    nonisolated private static func readCache(_ url: URL) -> [HFModel] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([HFModel].self, from: data)) ?? []
    }

    private func loadCache() {
        items = Self.readCache(Self.cacheURL).compactMap(Item.init)
        guard !items.isEmpty else { return }
        lastUpdated = (try? Self.cacheURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Refreshes if the cache is missing or older than `maxAge` seconds.
    func refreshIfStale(maxAge: TimeInterval = 25 * 60) async {
        if let d = lastUpdated, Date().timeIntervalSince(d) < maxAge, !items.isEmpty { return }
        await refresh()
    }

    private func notifyAboutArrivals() {
        let before = D.dictionary(forKey: "announced") as? [String: Double]
        let (arrived, announced) = Arrivals.pick(items.filter { $0.likes >= minLikes }, announced: before ?? [:], now: .now)
        D.set(announced, forKey: "announced")
        updateBadge()
        guard notify, before != nil else { return } // the first refresh only takes stock
        Notifier.shared.post(arrived.filter { passesFilters($0) && (category == nil || $0.category == category) && isNew($0) })
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }

        var urls: [URL] = []
        for p in Category.allCases.flatMap(\.pipelines) {
            for s in ["trendingScore", "createdAt", "likes"] {
                var c = URLComponents(string: "https://huggingface.co/api/models")!
                c.queryItems = [.init(name: "pipeline_tag", value: p), .init(name: "sort", value: s),
                                .init(name: "direction", value: "-1"), .init(name: "limit", value: "100")]
                urls.append(c.url!)
            }
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let results: [[HFModel]?] = await withTaskGroup(of: [HFModel]?.self) { group in
            for u in urls {
                group.addTask {
                    var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                    req.setValue("ModelInbox/\(version)", forHTTPHeaderField: "User-Agent")
                    guard let (data, resp) = try? await URLSession.shared.data(for: req),
                          (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                    return try? JSONDecoder().decode([HFModel].self, from: data)
                }
            }
            var out: [[HFModel]?] = []
            for await r in group { out.append(r) }
            return out
        }
        let loaded = results.compactMap { $0 }
        guard loaded.contains(where: { !$0.isEmpty }) else {
            error = "Couldn't reach Hugging Face"
            return
        }
        let incomplete = loaded.count < results.count
        if incomplete { error = "Some sources failed to load" }
        let cache = Self.cacheURL
        // Off the main thread: merging, parsing a few thousand models and writing the cache.
        items = await Task.detached(priority: .utility) {
            var merged: [String: HFModel] = [:]
            // After a partial failure, keep what was there before for the missing parts.
            for r in incomplete ? loaded + [Self.readCache(cache)] : loaded {
                for m in r where merged[m.id] == nil { merged[m.id] = m }
            }
            let raw = Array(merged.values)
            if let data = try? JSONEncoder().encode(raw) { try? data.write(to: cache, options: .atomic) }
            return raw.compactMap(Item.init)
        }.value
        lastUpdated = Date()
        notifyAboutArrivals()
    }
}
