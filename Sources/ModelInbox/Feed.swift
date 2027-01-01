import SwiftUI
import AppKit

struct Feed: View {
    @Environment(Store.self) private var store
    let snap: Store.Snapshot
    /// The row the keyboard is on.
    @State private var selected: String?
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if store.items.isEmpty {
                if store.loading || store.error == nil { Placeholder() } else {
                    Message(title: "Couldn't reach Hugging Face", text: "Check your internet connection. The app tries again by itself.", button: "Try again") { Task { await store.refresh() } }
                }
            } else if snap.feed.isEmpty {
                if store.unreadOnly, (snap.counts[store.category] ?? 0) > 0 {
                    Message(title: "You're all caught up", text: "New releases show up here.", button: "Show read ones") { store.unreadOnly = false }
                } else {
                    Message(title: "No models match", text: "Try other words or fewer filters.", button: store.hasFilters ? "Clear filters" : nil) { store.clearFilters() }
                }
            } else { list }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups(snap.feed), id: \.0) { title, rows in
                        if let title {
                            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.dim)
                                .padding(.leading, 24).padding(.top, 16).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                        }
                        ForEach(rows) { Row(item: $0, selected: focused && selected == $0.id) }
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 8)
            }
            .id("\(store.sort.rawValue) \(store.category?.rawValue ?? "")") // another list starts at the top
            .focusable().focusEffectDisabled().focused($focused)
            .onKeyPress(.downArrow) { move(1, reader) }
            .onKeyPress(.upArrow) { move(-1, reader) }
            .onKeyPress(.return) { act { store.open($0) } }
            .onKeyPress(.space) { act { store.setRead($0, store.isNew($0)) } }
            .onAppear { focused = true }
        }
    }

    private func move(_ step: Int, _ reader: ScrollViewProxy) -> KeyPress.Result {
        let all = snap.feed
        guard !all.isEmpty else { return .ignored }
        let now = selected.flatMap { s in all.firstIndex { $0.id == s } }
        let next = now.map { min(max($0 + step, 0), all.count - 1) } ?? 0
        selected = all[next].id
        reader.scrollTo(all[next].id)
        return .handled
    }
    private func act(_ what: (Item) -> Void) -> KeyPress.Result {
        guard let m = snap.feed.first(where: { $0.id == selected }) else { return .ignored }
        what(m)
        return .handled
    }

    /// Day sections when sorted by newest; one untitled section otherwise.
    func groups(_ feed: [Item]) -> [(String?, [Item])] {
        guard store.sort == .newest else { return [(nil, feed)] }
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        func bucket(_ d: Date) -> String {
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? 0
            return switch days {
            case ...0: "Today"
            case 1: "Yesterday"
            case ...7: "Last 7 days"
            case ...14: "Last 2 weeks"
            case ..<31: "Last month"
            default: "Older"
            }
        }
        var out: [(String?, [Item])] = []
        for m in feed {
            let b = bucket(m.created)
            if out.last?.0 == b { out[out.count - 1].1.append(m) } else { out.append((b, [m])) }
        }
        return out
    }
}

struct Message: View {
    let title: String, text: String
    var button: String?
    let action: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.9))
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.dim)
            if let button {
                Button(action: action) { Text(button).font(.system(size: 12, weight: .semibold)).modifier(ChipStyle(on: false)) }.buttonStyle(.plain).padding(.top, 10)
            }
        }
        .multilineTextAlignment(.center).padding(30)
    }
}

/// Rows without words while the very first list is loading.
struct Placeholder: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<12, id: \.self) { n in
                HStack(spacing: 12) {
                    Circle().frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().frame(width: [180, 130, 220, 150][n % 4], height: 10)
                        Capsule().frame(width: [110, 140, 90][n % 3], height: 8)
                    }
                    Spacer()
                }
                .frame(height: 52).padding(.leading, 24)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8).foregroundStyle(Palette.faint)
        .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
        .phaseAnimator([1, 0.5]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
        .accessibilityElement().accessibilityLabel("Loading models")
    }
}

struct Row: View {
    @Environment(Store.self) private var store
    let item: Item
    let selected: Bool
    @State private var hover = false

    private static let rel: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; return f
    }()

    private var unread: Bool { store.isNew(item) }
    private func open() { store.open(item, inBackground: NSEvent.modifierFlags.contains(.command)) }
    private func toggleRead() { store.setRead(item, unread) }

    var body: some View {
        HStack(spacing: 0) {
            // The dot sits in front, as in Mail, and can be clicked.
            Button(action: toggleRead) {
                Circle().fill(unread ? Palette.blue : .clear)
                    .overlay(Circle().strokeBorder(.white.opacity(hover && !unread ? 0.35 : 0), lineWidth: 1.2))
                    .frame(width: 8, height: 8).frame(width: 24, height: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(unread ? "Mark as read" : "Mark as unread")
            ZStack {
                Circle().fill(item.category.color.opacity(0.18))
                Image(systemName: item.category.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(item.category.color)
            }
            .frame(width: 34, height: 34).padding(.trailing, 12)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(item.name).font(.system(size: 14, weight: unread ? .bold : .medium))
                        .foregroundStyle(Palette.ink.opacity(unread ? 1 : 0.72)).lineLimit(1).truncationMode(.middle)
                    if item.isVariant { Text("Variant").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.dim).padding(.horizontal, 6).frame(height: 16).background(Capsule().fill(Palette.faint)).fixedSize() }
                }
                Text(details).font(.system(size: 12)).foregroundStyle(Palette.dim).lineLimit(1)
            }
            Spacer(minLength: 16)
            mac.frame(width: 24)
            HStack(spacing: 7) {
                Circle().fill(item.license.color).frame(width: 6, height: 6)
                Text(item.license.label)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink.opacity(0.7))
            .frame(width: 122, alignment: .leading).padding(.leading, 10).help(item.licenseID.isEmpty ? "No license given, so nothing is allowed by default" : "License: \(item.licenseID)")
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: 9))
                Text(item.likes.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))).monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.dim)
            .frame(width: 50, alignment: .trailing).padding(.trailing, 12)
        }
        .frame(height: 52)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(selected ? 0.1 : hover ? 0.055 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .pointerStyle(.link)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([unread ? "Unread" : nil, item.name, details, store.runsOnMac(item) ? "Mac-ready" : nil, item.license.label, "\(item.likes) likes"].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: unread ? "Mark as read" : "Mark as unread") { toggleRead() }
        .contextMenu {
            Button("Open on Hugging Face") { store.open(item) }
            if let v = store.macVersion(item) { Button("Open Mac Version") { Self.page(v) } }
            Button("Open \(item.org)'s Page") { Self.page(item.org) }
            Divider()
            Button(unread ? "Mark as Read" : "Mark as Unread") { toggleRead() }
            Button("Copy Model ID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.id, forType: .string)
            }
        }
    }

    private var details: String {
        [item.org, item.created > .now.addingTimeInterval(-60) ? "just now" : Self.rel.localizedString(for: item.created, relativeTo: .now), item.size.map { "\($0) parameters" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// Filled in when the model has Mac files itself; a click opens somebody else's Mac version if there is one.
    @ViewBuilder private var mac: some View {
        let icon = Image(systemName: "laptopcomputer").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(red: 0.72, green: 0.62, blue: 0.97))
        if item.macReady { icon.help("Mac-ready: has MLX, Core ML or GGUF files") }
        else if let v = store.macVersion(item) {
            Button { Self.page(v) } label: { icon.frame(width: 24, height: 30).contentShape(Rectangle()) }.buttonStyle(.plain).help("Mac version: \(v)")
        }
    }

    private static func page(_ path: String) { if let u = URL(string: "https://huggingface.co/\(path)") { NSWorkspace.shared.open(u) } }
}
