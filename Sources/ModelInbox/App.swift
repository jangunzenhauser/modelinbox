import SwiftUI
import AppKit
import Sparkle

@main
struct ModelInboxApp: App {
    @State private var store = Store()
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    #if DEBUG
    private static let minHeight: CGFloat = DebugSnapshot.path == nil ? 440 : 300 // website shots are flatter
    #else
    private static let minHeight: CGFloat = 440
    #endif

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        Notifier.shared.setUp()
        #if DEBUG
        DebugSnapshot.scheduleIfAsked()
        #endif
    }

    var body: some Scene {
        WindowGroup("Model Inbox", id: "main") {
            FeedView()
                .environment(store)
                .frame(minWidth: 620, minHeight: Self.minHeight)
                .preferredColorScheme(.dark)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await store.recheckPermission(); await store.refreshIfStale() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 700)
        .commands {
            AppCommands(updater: updater.updater)
            CommandGroup(replacing: .newItem) { // one window is enough
                Button("Refresh") { Task { await store.refresh() } }.keyboardShortcut("r")
            }
        }

        Window("About Model Inbox", id: "about") {
            AboutView().preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView().environment(store).preferredColorScheme(.dark)
        }
    }
}

struct AppCommands: Commands {
    let updater: SPUUpdater
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Model Inbox") { openWindow(id: "about") }
            Button("Check for Updates…") { updater.checkForUpdates() }
        }
    }
}

// MARK: - Palette

enum Palette {
    static let bg = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let ink = Color.white
    static let dim = Color.white.opacity(0.5)
    static let faint = Color.white.opacity(0.07)
    static let hover = Color.white.opacity(0.11)
    static let blue = Color(red: 0.42, green: 0.62, blue: 1)
}

// MARK: - Window

struct FeedView: View {
    @Environment(Store.self) private var store

    var body: some View {
        let snap = store.snapshot
        VStack(spacing: 0) {
            Header(snap: snap).padding(.horizontal, Header.inset).padding(.top, 8).padding(.bottom, 12)
            Rectangle().fill(Palette.faint).frame(height: 1)
            Feed(snap: snap)
                .overlay(alignment: .bottom) { NotifyCard().padding(16) }
            Rectangle().fill(Palette.faint).frame(height: 1)
            Footer(snap: snap).padding(.horizontal, 18).frame(height: 34)
        }
        .background(Palette.bg.ignoresSafeArea())
    }
}

/// Floats over the feed: the first-launch question, then a pointer to the macOS banner until it's answered.
struct NotifyCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let waiting = store.permissionIssue == .unanswered
        ZStack {
            if waiting || store.offerNotify {
                HStack(spacing: 14) {
                    Image(systemName: waiting ? "arrow.up.right" : "bell.fill")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.blue)
                        .frame(width: 34, height: 34).background(Circle().fill(Palette.blue.opacity(0.18)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(waiting ? "Choose Options, then Allow" : "Get notified about new models?")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(waiting ? "In the macOS banner at the top right of your screen." : "From established accounts, and any that get popular.")
                            .font(.system(size: 11)).foregroundStyle(Palette.dim)
                    }
                    .lineLimit(1).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                    if !waiting {
                        TextButton(title: "Not now") { Task { await store.answerOffer(false) } }
                        Button { Task { await store.answerOffer(true) } } label: {
                            Text("Notify me").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 28).background(Capsule().fill(.white))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 14).padding(.trailing, 16).frame(height: 62).frame(maxWidth: 440)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(red: 0.13, green: 0.13, blue: 0.145)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
                .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: store.offerNotify)
        .animation(.spring(duration: 0.35), value: waiting)
        .task {
            #if DEBUG
            if DebugSnapshot.path != nil { return }
            #endif
            await store.offerNotifyOnFirstLaunch()
        }
    }
}

// MARK: - Header: search + sort, then types, then filters

struct Header: View {
    static let inset: CGFloat = 18
    @Environment(Store.self) private var store
    let snap: Store.Snapshot

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.dim)
                    TextField("Search models", text: $store.search).textFieldStyle(.plain).font(.system(size: 13))
                    if !store.search.isEmpty {
                        Button { store.search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.dim)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 30)
                .background(Capsule().fill(Palette.faint))
                Segments(options: SortOrder.allCases, selection: $store.sort) { $0.rawValue }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    Chip(title: "All", count: snap.counts[nil] ?? 0, new: snap.newCounts[nil] ?? 0,
                         on: store.category == nil) { store.category = nil }
                    ForEach(Category.allCases) { c in
                        Chip(title: c.rawValue, symbol: c.symbol, tint: c.color, count: snap.counts[c] ?? 0,
                             new: snap.newCounts[c] ?? 0, on: store.category == c) { store.category = c }
                    }
                }
                .padding(.horizontal, Header.inset)
            }
            .scrollIndicators(.never)
            .padding(.horizontal, -Header.inset) // scrolls right up to the window edges
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    Toggle2(title: "Unread", symbol: "circle.fill", on: $store.unreadOnly)
                    Toggle2(title: "Commercial use allowed", symbol: "checkmark.seal.fill", on: $store.commercialOnly)
                    Toggle2(title: "Mac-ready", symbol: "laptopcomputer", on: $store.macReadyOnly)
                        .help("Has MLX, Core ML or GGUF files")
                    Toggle2(title: "Variants", symbol: "square.on.square", on: $store.includeVariants)
                        .help("Include quantized copies, finetunes and LoRAs")
                    FollowersMenu(minimum: $store.minFollowers)
                }
                .padding(.horizontal, Header.inset)
            }
            .scrollIndicators(.never)
            .padding(.horizontal, -Header.inset)
        }
    }
}

// MARK: - Footer: counts, mark all read, last update + refresh

struct Footer: View {
    @Environment(Store.self) private var store
    let snap: Store.Snapshot

    var body: some View {
        HStack(spacing: 14) {
            Text("\(snap.feed.count) models").monospacedDigit()
            let unread = snap.newCounts[nil] ?? 0
            if unread > 0 {
                Text("\(unread) unread").foregroundStyle(Palette.blue).monospacedDigit()
                TextButton(title: "Mark all read") { store.markAllSeen() }
            }
            Spacer()
            if store.permissionIssue == .denied {
                TextButton(title: "Allow in System Settings…") { Notifier.openSystemSettings() }
            }
            Button { Task { await store.setNotify(!store.notify) } } label: {
                Image(systemName: store.notify ? "bell.fill" : "bell.slash").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain).foregroundStyle(store.notify ? Palette.ink.opacity(0.8) : Palette.dim)
            .help(store.notify ? "Notifications on, whatever your filters" : "Notify me about new models")
            .accessibilityLabel("Notifications").accessibilityValue(store.notify ? "On" : "Off")
            if let e = store.error { Text(e).foregroundStyle(.orange) }
            if store.loading { Text("Updating…") }
            else if let d = store.lastUpdated { Text("Updated \(d.formatted(date: Calendar.current.isDateInToday(d) ? .omitted : .abbreviated, time: .shortened))") }
            Button { Task { await store.refresh() } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(store.loading ? 360 : 0))
                    .animation(store.loading ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: store.loading)
            }
            .buttonStyle(.plain).foregroundStyle(Palette.dim).help("Refresh (⌘R)").accessibilityLabel("Refresh").disabled(store.loading)
            SettingsLink {
                Image(systemName: "gearshape.fill").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain).foregroundStyle(Palette.dim).help("Settings (⌘,)").accessibilityLabel("Settings")
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.dim).lineLimit(1)
    }
}

// MARK: - Controls

struct Chip: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = .white
    let count: Int?
    let new: Int
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(on ? Color.black : tint == .white ? Palette.dim : tint)
                }
                Text(title).font(.system(size: 13, weight: .semibold))
                if new > 0 {
                    Text("\(new) new").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(on ? Color.blue : Palette.blue)
                } else if let count {
                    Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(on ? Color.black.opacity(0.45) : Palette.dim)
                }
            }
            .foregroundStyle(on ? Color.black : Palette.ink.opacity(0.85))
            .padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(on ? Color.white : hover ? Palette.hover : Palette.faint))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The minimum number of followers, always visible because it hides most uploads.
struct FollowersMenu: View {
    @Binding var minimum: Int
    @State private var hover = false

    var body: some View {
        let on = minimum != Store.defaultFollowers
        Menu {
            Picker("Made by accounts with", selection: $minimum) {
                ForEach(Store.followerSteps, id: \.self) { Text(Self.label($0)).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill").font(.system(size: 10, weight: .bold))
                Text(Self.label(minimum)).font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(on ? Color.black : Palette.ink.opacity(0.8))
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(on ? Color.white : hover ? Palette.hover : Palette.faint))
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help(minimum == 0 ? "Shows every upload" : "Shows models from accounts with \(minimum.formatted())+ followers on Hugging Face, and any model with \(Store.popularLikes)+ likes")
    }

    static func label(_ n: Int) -> String { n == 0 ? "Everyone" : "\(n.formatted())+ followers" }
}

struct Toggle2: View {
    let title: String
    let symbol: String
    @Binding var on: Bool
    @State private var hover = false

    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark" : symbol).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(on ? Color.black : Palette.ink.opacity(0.8))
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(on ? Color.white : hover ? Palette.hover : Palette.faint))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct Segments<T: Hashable & Identifiable>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { o in
                let on = o == selection
                Button { selection = o } label: {
                    Text(label(o)).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(on ? Palette.ink : Palette.dim)
                        .padding(.horizontal, 11).frame(height: 26)
                        .background(Capsule().fill(on ? Palette.hover : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.faint))
    }
}

struct TextButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? Palette.ink : Palette.dim)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Feed

struct Feed: View {
    @Environment(Store.self) private var store
    let snap: Store.Snapshot

    var body: some View {
        Group {
            if store.items.isEmpty {
                if store.loading { ProgressView().controlSize(.small) } else { Empty(text: store.error ?? "Nothing loaded yet") }
            } else if snap.feed.isEmpty {
                Empty(text: "No models match these filters")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(groups(snap.feed), id: \.0) { title, rows in
                            if let title {
                                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.dim)
                                    .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
                            }
                            ForEach(rows) { Row(item: $0) }
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 8)
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Day sections when sorted by newest; one untitled section otherwise.
    func groups(_ feed: [Item]) -> [(String?, [Item])] {
        guard store.sort == .newest else { return [(nil, feed)] }
        let cal = Calendar.current
        func bucket(_ d: Date) -> String {
            if cal.isDateInToday(d) { return "Today" }
            if cal.isDateInYesterday(d) { return "Yesterday" }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
            return days < 7 ? "This week" : days < 14 ? "Last week" : days < 31 ? "This month" : "Earlier"
        }
        var out: [(String?, [Item])] = []
        for m in feed {
            let b = bucket(m.created)
            if out.last?.0 == b { out[out.count - 1].1.append(m) } else { out.append((b, [m])) }
        }
        return out
    }
}

struct Empty: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 13)).foregroundStyle(Palette.dim) }
}

struct Row: View {
    @Environment(Store.self) private var store
    let item: Item
    @State private var hover = false

    private static let rel: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; return f
    }()

    private var unread: Bool { store.isNew(item) }

    private func open() {
        store.setRead(item, true)
        NSWorkspace.shared.open(item.url)
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(item.category.color.opacity(0.18))
                Image(systemName: item.category.symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(item.category.color)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(item.name).font(.system(size: 14, weight: unread ? .bold : .regular))
                        .foregroundStyle(unread ? Palette.ink : Palette.ink.opacity(0.72)).lineLimit(1)
                    if unread { Circle().fill(Palette.blue).frame(width: 7, height: 7).accessibilityLabel("Unread") }
                }
                Text("\(item.org) · \(Self.rel.localizedString(for: item.created, relativeTo: .now))")
                    .font(.system(size: 12)).foregroundStyle(Palette.dim).lineLimit(1)
            }
            Spacer(minLength: 12)
            if item.isVariant { Pill(text: "Variant", color: .gray) }
            if item.macReady { Pill(text: "Mac-ready", color: Color(red: 0.66, green: 0.52, blue: 0.95)) }
            Pill(text: item.license.label, color: item.license.color).help(item.licenseID)
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: 9))
                Text(item.likes.formatted(.number.notation(.compactName))).monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.dim)
            .frame(width: 52, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Color.white.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .pointerStyle(.link)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .help("Open \(item.id) on Hugging Face")
        .contextMenu {
            Button(unread ? "Mark as read" : "Mark as unread") { store.setRead(item, unread) }
            Button("Open on Hugging Face", action: open)
            Button("Copy model ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.id, forType: .string)
            }
        }
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 9).frame(height: 22)
            .background(Capsule().fill(color.opacity(0.28)))
            .overlay(Capsule().strokeBorder(color.opacity(0.65), lineWidth: 1))
            .padding(1).drawingGroup().padding(-1)
            .fixedSize()
    }
}

// MARK: - About & Settings

struct AboutView: View {
    var version: String {
        let i = Bundle.main.infoDictionary
        return "Version \(i?["CFBundleShortVersionString"] as? String ?? "1.0") (\(i?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            VStack(spacing: 3) {
                Text("Model Inbox").font(.system(size: 20, weight: .bold))
                Text(version).font(.system(size: 12)).foregroundStyle(Palette.dim)
            }
            Text("New open AI models from Hugging Face, as an inbox.")
                .font(.system(size: 13)).foregroundStyle(Palette.ink.opacity(0.85)).multilineTextAlignment(.center)
            Text("Data from Hugging Face. License labels are a quick guide based on each model's license tag: always read the full license before you ship.")
                .font(.system(size: 11)).foregroundStyle(Palette.dim).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Link("Made by Jan Gunzenhauser", destination: URL(string: "https://jangunzenhauser.de/en/")!)
                Link("Website", destination: URL(string: "https://jangunzenhauser.de/en/modelinbox/")!)
                Link("GitHub", destination: URL(string: "https://github.com/jangunzenhauser/modelinbox")!)
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 24)
        .frame(width: 370)
        .background(Palette.bg.ignoresSafeArea())
    }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @State private var login = LoginItem.isOn

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { store.notify }, set: { v in Task { await store.setNotify(v) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notify me about new models").font(.system(size: 13, weight: .semibold))
                    Text("Whatever your filters. Variants are left out.")
                        .font(.system(size: 11)).foregroundStyle(Palette.dim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("From").font(.system(size: 13, weight: .semibold))
                    Text(store.notifyMinFollowers == 0 ? "Every upload. Expect dozens a day." : "Right after release. From smaller accounts once a model has \(Store.popularLikes) likes.")
                        .font(.system(size: 11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Picker("", selection: Binding(get: { store.notifyMinFollowers }, set: { store.notifyMinFollowers = $0 })) {
                    ForEach(Store.followerSteps, id: \.self) { Text(FollowersMenu.label($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            .disabled(!store.notify).opacity(store.notify ? 1 : 0.5)
            if store.permissionIssue == .denied {
                TextButton(title: "Allow notifications in System Settings…") { Notifier.openSystemSettings() }
                    .font(.system(size: 11, weight: .medium))
            }
            Toggle(isOn: $login) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open at login").font(.system(size: 13, weight: .semibold))
                    Text("Keeps checking in the background, every 30 minutes.")
                        .font(.system(size: 11)).foregroundStyle(Palette.dim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: login) { _, v in LoginItem.set(v); login = LoginItem.isOn }
        }
        .toggleStyle(.switch)
        .padding(24).frame(width: 380)
        .background(Palette.bg.ignoresSafeArea())
    }
}

#if DEBUG
/// Renders the main window to a PNG at 2x for the website: launch with MODELINBOX_SNAPSHOT=/path.png
@MainActor
enum DebugSnapshot {
    static let path = ProcessInfo.processInfo.environment["MODELINBOX_SNAPSHOT"]

    static func scheduleIfAsked() {
        guard let path else { return }
        Task {
            try? await Task.sleep(for: .seconds(12))
            guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }),
                  let v = w.contentView?.superview else { return }
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(nil)
            // Plain shot at `path`; next to it the two sizes shown on the website's MacBook (wide and phone).
            for (size, file) in [(NSSize(width: 900, height: 700), path),
                                 (NSSize(width: 880, height: 550), path.replacingOccurrences(of: ".png", with: "-mac.png")),
                                 (NSSize(width: 640, height: 400), path.replacingOccurrences(of: ".png", with: "-mac-narrow.png"))] {
                w.setContentSize(size)
                try? await Task.sleep(for: .seconds(1))
                let b = v.bounds
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                rep.size = b.size
                v.cacheDisplay(in: b, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
            }
        }
    }
}
#endif
