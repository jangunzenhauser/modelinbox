import AppKit
import Observation

private var D: UserDefaults { .standard }

enum SortOrder: String, CaseIterable, Identifiable {
    case trending = "Trending", newest = "Newest", likes = "Most liked"
    var id: String { rawValue }
}

@MainActor @Observable
final class Store {
    /// The window, the menus and the notifications all work on the same one.
    static let shared = Store()

    private(set) var items: [Item] = []
    private(set) var loading = false
    private(set) var error: String?
    /// Why notifications couldn't be turned on, if they couldn't.
    private(set) var permissionIssue: Notifier.Permission?
    /// First launch: the app's own question, shown before macOS asks, because macOS asks only once.
    private(set) var offerNotify = false
    private(set) var lastUpdated: Date?
    @ObservationIgnored private var failed = false

    // Filter settings, remembered between launches.
    var category: Category? { didSet { D.set(category?.rawValue ?? "all", forKey: "category") } }
    var sort: SortOrder { didSet { D.set(sort.rawValue, forKey: "sort") } }
    var commercialOnly: Bool { didSet { D.set(commercialOnly, forKey: "commercialOnly") } }
    var macReadyOnly: Bool { didSet { D.set(macReadyOnly, forKey: "macReadyOnly") } }
    var includeVariants: Bool { didSet { D.set(includeVariants, forKey: "includeVariants"); updateBadge() } }
    var unreadOnly: Bool { didSet { D.set(unreadOnly, forKey: "unreadOnly") } }
    /// Notify about every newly released model. The filters only affect the list.
    var notify: Bool { didSet { D.set(notify, forKey: "notify") } }
    var search = ""
    /// The list shows models from accounts with at least this many followers, and any model that got popular anyway.
    var minFollowers: Int { didSet { D.set(minFollowers, forKey: "minFollowers"); updateBadge(); Task { await updateFollowers() } } }
    /// Notifications have their own minimum, so changing the list never silences them.
    var notifyMinFollowers: Int { didSet { D.set(notifyMinFollowers, forKey: "notifyMinFollowers"); takeStock(afresh: true) } }
    static let followerSteps = [0, 10, 100, 1000]
    static let defaultFollowers = 100
    /// With this many likes a model counts as popular, whoever made it.
    static let popularLikes = 20
    private var followers = Followers(contentsOf: Store.followersURL)
    private var lookingUp = false
    private var macVersions = MacVersions(contentsOf: Store.macURL)
    /// What "Mark all read" just did, as long as it can be undone.
    private(set) var undo: (ids: Set<String>, count: Int)?
    private var undoCount = 0
    /// Counts up when the search field should take the keyboard.
    var searchRequests = 0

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
    private static var followersURL: URL { dir.appendingPathComponent("followers.json") }
    private static var macURL: URL { dir.appendingPathComponent("mac-versions.json") }
    nonisolated private static let agent = "ModelInbox/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")"

    private init() {
        category = Category(rawValue: D.string(forKey: "category") ?? "")
        sort = SortOrder(rawValue: D.string(forKey: "sort") ?? "") ?? .trending
        commercialOnly = D.bool(forKey: "commercialOnly")
        macReadyOnly = D.bool(forKey: "macReadyOnly")
        includeVariants = D.bool(forKey: "includeVariants")
        unreadOnly = D.bool(forKey: "unreadOnly")
        notify = D.bool(forKey: "notify")
        minFollowers = D.object(forKey: "minFollowers") as? Int ?? Self.defaultFollowers
        notifyMinFollowers = D.object(forKey: "notifyMinFollowers") as? Int ?? Self.defaultFollowers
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
                // After a failure, such as no internet right after waking up, the next try comes soon.
                try? await Task.sleep(for: .seconds(self?.failed == true ? 2 * 60 : 30 * 60))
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
        isNotable(m)
            && (includeVariants || !m.isVariant)
            && (!commercialOnly || m.license.allowsCommercial)
            && (!macReadyOnly || runsOnMac(m))
    }

    var hasFilters: Bool { category != nil || commercialOnly || macReadyOnly || unreadOnly || !search.isEmpty }
    func clearFilters() { category = nil; commercialOnly = false; macReadyOnly = false; unreadOnly = false; search = "" }

    /// Has Mac files itself, or somebody has converted it.
    func runsOnMac(_ m: Item) -> Bool { m.macReady || macVersions[m.id] != nil }
    func macVersion(_ m: Item) -> String? { m.macReady ? nil : macVersions[m.id] }

    private func hasFollowers(_ m: Item, _ minimum: Int) -> Bool { minimum == 0 || (followers[m.org] ?? 0) >= minimum }
    /// Pages without any model files are adverts or announcements. They show up once the files are there.
    private func isNotable(_ m: Item) -> Bool { m.likes >= Self.popularLikes || (m.hasFiles && hasFollowers(m, minFollowers)) }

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
    /// For the Dock badge. Leaves out what the feed hides by default: small accounts and, unless shown, variants.
    var unreadCount: Int {
        items.lazy.filter { self.isNotable($0) && (self.includeVariants || !$0.isVariant) && self.isNew($0) }.count
    }

    func setRead(_ m: Item, _ read: Bool) {
        if read { seen.insert(m.id); keptUnread.remove(m.id) } else { seen.remove(m.id); keptUnread.insert(m.id) }
        saveSeen()
    }

    func markAllSeen() {
        // Not the ones still hidden by the followers minimum: they should show up as unread once they pass it.
        let marked = Set(items.lazy.filter { self.isNotable($0) && self.isNew($0) }.map(\.id))
        guard !marked.isEmpty else { return }
        let shown = unreadCount // hidden variants are marked too, but nobody has seen them
        seen.formUnion(marked)
        keptUnread = []
        saveSeen()
        undo = (marked, shown)
        undoCount += 1
        let mine = undoCount
        Task { try? await Task.sleep(for: .seconds(8)); if undoCount == mine { undo = nil } }
    }

    func undoMarkAll() {
        guard let u = undo?.ids else { return }
        undo = nil
        seen.subtract(u)
        keptUnread.formUnion(u.filter { id in items.contains { $0.id == id && $0.created <= unreadSince } })
        saveSeen()
    }

    /// Opens the model's page and marks it as read.
    func open(_ m: Item, inBackground: Bool = false) {
        setRead(m, true)
        let c = NSWorkspace.OpenConfiguration()
        c.activates = !inBackground
        NSWorkspace.shared.open(m.url, configuration: c)
    }
    func open(id: String) { if let m = items.first(where: { $0.id == id }) { open(m) } }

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
        let raw = Self.readCache(Self.cacheURL)
        items = raw.compactMap(Item.init)
        macVersions.add(items)
        // A cache from before 1.1 doesn't know about files yet, so it is replaced right away.
        guard raw.contains(where: { $0.hasFiles != nil }) else { return }
        lastUpdated = (try? Self.cacheURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Refreshes if the cache is missing or older than `maxAge` seconds.
    func refreshIfStale(maxAge: TimeInterval = 25 * 60) async {
        if let d = lastUpdated, Date().timeIntervalSince(d) < maxAge, !items.isEmpty { return }
        await refresh()
    }

    /// Looks up the accounts whose followers decide whether a model shows up. Newest releases first, originals before variants.
    private func updateFollowers() async {
        guard !lookingUp, max(minFollowers, notifyMinFollowers) > 0 else { return }
        lookingUp = true
        defer { lookingUp = false }
        let open = items.filter { $0.hasFiles && $0.likes < Self.popularLikes }.sorted { $0.created > $1.created }
        let due = followers.due((open.filter { !$0.isVariant } + open.filter(\.isVariant)).map(\.org))
        guard !due.isEmpty else { return }
        followers.add(await Followers.fetch(due, agent: Self.agent))
        followers.save(to: Self.followersURL)
        updateBadge()
    }

    private func notifyAboutArrivals() {
        let first = D.object(forKey: "notifyFrom") == nil
        let arrived = takeStock(afresh: first)
        updateBadge()
        guard notify, !first else { return } // the first refresh only takes stock
        Notifier.shared.post(arrived.filter(isNew))
    }

    /// Records every model that qualifies for a notification right now and returns the ones that are new to the record.
    /// Followers count for models released from now on, popularity also for slightly older ones that take off later.
    /// When the minimum changes, the record starts afresh, so existing models aren't announced in a pile.
    @discardableResult
    private func takeStock(afresh: Bool = false) -> [Item] {
        guard !items.isEmpty else { return [] }
        if afresh { D.set(Date(), forKey: "notifyFrom") }
        let from = D.object(forKey: "notifyFrom") as? Date ?? .now
        let before = afresh ? [:] : D.dictionary(forKey: "notified") as? [String: Double] ?? [:]
        let worthy = items.filter {
            !$0.isVariant && ($0.likes >= Self.popularLikes || ($0.hasFiles && $0.created > from && hasFollowers($0, notifyMinFollowers)))
        }
        let (arrived, notified) = Arrivals.pick(worthy, announced: before, now: .now)
        D.set(notified, forKey: "notified")
        return arrived
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }

        var urls: [URL] = []
        for p in Category.allCases.flatMap(\.pipelines) {
            for o in ["trendingScore", "createdAt", "likes"] { urls.append(Self.query(p, sort: o, limit: 100, fields: APIModel.fields)) }
        }
        let results = await Self.load(urls)
        let loaded = results.compactMap { $0 }
        guard loaded.contains(where: { !$0.isEmpty }) else {
            error = "Couldn't reach Hugging Face"
            failed = true
            return
        }
        let incomplete = loaded.count < results.count
        failed = incomplete
        if incomplete { error = "Some models didn't load, trying again soon" }
        let cache = Self.cacheURL
        // Off the main thread: merging, parsing a few thousand models and writing the cache.
        items = await Task.detached(priority: .utility) {
            var merged: [String: HFModel] = [:]
            // After a partial failure, keep what was there before for the missing parts.
            for r in incomplete ? loaded + [Self.readCache(cache)] : loaded {
                for m in r { merged[m.id] = merged[m.id]?.merged(with: m) ?? m }
            }
            let raw = Array(merged.values)
            if let data = try? JSONEncoder().encode(raw) { try? data.write(to: cache, options: .atomic) }
            return raw.compactMap(Item.init)
        }.value
        lastUpdated = Date()
        macVersions.add(items)
        await updateFollowers()
        notifyAboutArrivals()
        await updateMacVersions()
    }

    private func updateMacVersions() async {
        guard Date().timeIntervalSince(macVersions.checked) > MacVersions.maxAge else { return }
        let urls = Category.allCases.flatMap(\.pipelines).flatMap { p in
            MacVersions.libraries.map { Self.query(p, sort: "likes", limit: 500, library: $0, fields: ["tags", "likes"]) }
        }
        let results = await Self.load(urls)
        guard !results.contains(where: { $0 == nil }) else { return } // tries again next time
        var new = MacVersions(results.compactMap { $0 }.flatMap { $0 }, checked: .now)
        new.add(items)
        macVersions = new
        new.save(to: Self.macURL)
    }

    nonisolated private static func query(_ pipeline: String, sort: String, limit: Int, library: String? = nil, fields: [String]) -> URL {
        var c = URLComponents(string: "https://huggingface.co/api/models")!
        #if DEBUG
        if let h = ProcessInfo.processInfo.environment["MODELINBOX_HOST"] { c.host = h } // to see what happens without internet
        #endif
        c.queryItems = [.init(name: "pipeline_tag", value: pipeline), .init(name: "sort", value: sort),
                        .init(name: "direction", value: "-1"), .init(name: "limit", value: "\(limit)")]
            + (library.map { [.init(name: "filter", value: $0)] } ?? [])
            + fields.map { .init(name: "expand[]", value: $0) }
        return c.url!
    }

    /// Six at a time. Nil for every request that failed. Over the limit, asking on is pointless, so the rest is left out.
    nonisolated private static func load(_ urls: [URL]) async -> [[HFModel]?] {
        await withTaskGroup(of: (models: [HFModel]?, limited: Bool).self) { group in
            var rest = urls[...], out: [[HFModel]?] = []
            func next() {
                guard let u = rest.popFirst() else { return }
                group.addTask {
                    var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                    req.setValue(agent, forHTTPHeaderField: "User-Agent")
                    guard let (data, r) = try? await URLSession.shared.data(for: req), let resp = r as? HTTPURLResponse else { return (nil, false) }
                    guard resp.statusCode == 200 else { return (nil, resp.statusCode == 429) }
                    return ((try? JSONDecoder().decode([APIModel].self, from: data))?.map(\.model), false)
                }
            }
            for _ in 0..<6 { next() }
            for await r in group {
                out.append(r.models)
                if r.limited { out += rest.map { _ in nil }; rest = [] } else { next() }
            }
            return out
        }
    }
}
