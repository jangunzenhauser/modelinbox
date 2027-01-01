import SwiftUI
import AppKit
import Sparkle

@main
struct ModelInboxApp: App {
    private let store = Store.shared
    private let updater = SPUStandardUpdaterController(startingUpdater: Self.checksForUpdates, updaterDelegate: nil, userDriverDelegate: nil)

    #if DEBUG
    private static let minHeight: CGFloat = DebugSnapshot.path == nil ? 440 : 300 // website shots are flatter
    private static let checksForUpdates = DebugSnapshot.path == nil
    #else
    private static let minHeight: CGFloat = 440
    private static let checksForUpdates = true
    #endif

    init() {
        #if DEBUG
        NSApplication.shared.setActivationPolicy(DebugSnapshot.path == nil ? .regular : .prohibited) // never in the way
        #else
        NSApplication.shared.setActivationPolicy(.regular)
        #endif
        Notifier.shared.setUp()
        Notifier.shared.open = { Store.shared.open(id: $0) }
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
            FeedCommands(store: store)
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

/// Everything in the window also works from the keyboard.
struct FeedCommands: Commands {
    @Bindable var store: Store

    var body: some Commands {
        CommandGroup(replacing: .newItem) { // one window is enough
            Button("Refresh") { Task { await store.refresh() } }.keyboardShortcut("r")
            Button("Mark All as Read") { store.markAllSeen() }.keyboardShortcut("k", modifiers: [.command, .shift]).disabled(store.unreadCount == 0)
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { store.searchRequests += 1 }.keyboardShortcut("f")
        }
        CommandGroup(before: .toolbar) {
            Picker("Sort By", selection: $store.sort) { ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) } }
            Divider()
            Button("All") { store.category = nil }.keyboardShortcut("1")
            ForEach(Array(Category.allCases.enumerated()), id: \.element) { n, c in
                Button(c.rawValue) { store.category = c }.keyboardShortcut(KeyEquivalent(Character("\(n + 2)")))
            }
            Divider()
            Toggle("Unread Only", isOn: $store.unreadOnly).keyboardShortcut("u", modifiers: [.command, .shift])
            Button("Clear Filters") { store.clearFilters() }.disabled(!store.hasFilters)
            Divider()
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
    static let card = Color(red: 0.13, green: 0.13, blue: 0.145)
    static let orange = Color(red: 0.95, green: 0.66, blue: 0.35)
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
                .overlay(alignment: .bottom) { ZStack { NotifyCard(); UndoCard() }.padding(16) }
            Rectangle().fill(Palette.faint).frame(height: 1)
            Footer(snap: snap).padding(.horizontal, Header.inset).frame(height: 34)
        }
        .background(Palette.bg.ignoresSafeArea())
    }
}
