import SwiftUI

// MARK: - Search + sort, then types, then filters

struct Header: View {
    static let inset: CGFloat = 18
    @Environment(Store.self) private var store
    @FocusState private var searching: Bool
    let snap: Store.Snapshot

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.dim)
                    TextField("Search models", text: $store.search).textFieldStyle(.plain).font(.system(size: 13))
                        .focused($searching)
                        .onExitCommand { store.search = ""; searching = false }
                    if !store.search.isEmpty {
                        Button { store.search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.dim)
                        }.buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 30)
                .background(Capsule().fill(Palette.faint))
                .overlay(Capsule().strokeBorder(.white.opacity(searching ? 0.28 : 0)))
                .contentShape(Capsule()).onTapGesture { searching = true }
                .animation(.easeOut(duration: 0.15), value: searching)
                .onChange(of: store.searchRequests) { searching = true }
                Segments(options: SortOrder.allCases, selection: $store.sort) { $0.rawValue }
            }
            Strip(selected: store.category?.id ?? "all") {
                Chip(title: "All", new: snap.newCounts[nil] ?? 0, count: snap.counts[nil] ?? 0, on: store.category == nil) { store.category = nil }.id("all")
                ForEach(Category.allCases) { c in
                    Chip(title: c.rawValue, symbol: c.symbol, tint: c.color, new: snap.newCounts[c] ?? 0, count: snap.counts[c] ?? 0,
                         on: store.category == c) { store.category = c }.id(c.id)
                }
            }
            Strip {
                Toggle2(title: "Unread", symbol: "circle.fill", on: $store.unreadOnly)
                Toggle2(title: "Commercial use", symbol: "checkmark.seal.fill", on: $store.commercialOnly)
                    .help("Only licenses that allow commercial use, some with conditions")
                Toggle2(title: "Mac-ready", symbol: "laptopcomputer", on: $store.macReadyOnly)
                    .help("Has MLX, Core ML or GGUF files, or somebody has converted it")
                Toggle2(title: "Variants", symbol: "square.on.square", on: $store.includeVariants)
                    .help("Include quantized copies, finetunes and LoRAs")
                FollowersMenu(minimum: $store.minFollowers)
            }
        }
    }
}

/// A row of chips that scrolls right up to the window edges and fades out where it goes on.
struct Strip<V: View>: View {
    var selected: String? = nil
    @ViewBuilder let content: V
    @State private var more: (left: Bool, right: Bool) = (false, false)

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) { HStack(spacing: 5) { content }.padding(.horizontal, Header.inset) }
                .scrollIndicators(.never)
                .onScrollGeometryChange(for: [Bool].self) { g in
                    [g.contentOffset.x > 4, g.contentOffset.x + g.containerSize.width < g.contentSize.width - 4]
                } action: { _, m in more = (m[0], m[1]) }
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(more.left ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(more.right ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                    }
                }
                .onChange(of: selected) { if let selected { withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(selected, anchor: .center) } } }
        }
        .padding(.horizontal, -Header.inset)
    }
}

// MARK: - Footer: counts, mark all read, last update + refresh

struct Footer: View {
    @Environment(Store.self) private var store
    let snap: Store.Snapshot

    var body: some View {
        HStack(spacing: 14) {
            Text(snap.feed.count == 1 ? "1 model" : "\(snap.feed.count.formatted()) models").monospacedDigit()
            if store.unreadCount > 0 { TextButton(title: "Mark all read") { store.markAllSeen() }.help("⇧⌘K, also those your filters hide") }
            Spacer()
            if store.permissionIssue == .denied {
                TextButton(title: "Allow in System Settings…") { Notifier.openSystemSettings() }
            }
            if store.loading { Text("Updating…") }
            else if let e = store.error { Text(e).foregroundStyle(Palette.orange) }
            else if let d = store.lastUpdated { Text("Updated \(d.formatted(date: Calendar.current.isDateInToday(d) ? .omitted : .abbreviated, time: .shortened))") }
            HStack(spacing: 2) {
                IconButton(symbol: "arrow.clockwise", name: "Refresh", help: "Refresh (⌘R)", turning: store.loading) { Task { await store.refresh() } }.disabled(store.loading)
                IconButton(symbol: store.notify ? "bell.fill" : "bell.slash", name: "Notifications", help: store.notify ? "Notifications on, whatever your filters" : "Notify me about new models", lit: store.notify) {
                    Task { await store.setNotify(!store.notify) }
                }
                .accessibilityValue(store.notify ? "On" : "Off")
                SettingsLink { IconLabel(symbol: "gearshape.fill") }.buttonStyle(.plain).help("Settings (⌘,)").accessibilityLabel("Settings")
            }
            .padding(.trailing, -7)
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.dim).lineLimit(1)
    }
}

/// A symbol with enough room around it to hit it.
struct IconLabel: View {
    let symbol: String
    var lit = false, turning = false
    @State private var hover = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).symbolEffect(.rotate, options: .repeat(.continuous), isActive: turning)
            .foregroundStyle(hover || lit ? Palette.ink.opacity(0.85) : Palette.dim)
            .frame(width: 26, height: 24).background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Palette.faint : .clear))
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
struct IconButton: View {
    let symbol: String, name: String, help: String
    var lit = false, turning = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { IconLabel(symbol: symbol, lit: lit, turning: turning) }.buttonStyle(.plain).help(help).accessibilityLabel(name)
    }
}

// MARK: - Controls

/// The look all chips share.
struct ChipStyle: ViewModifier {
    let on: Bool
    var height: CGFloat = 28, inset: CGFloat = 11
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .foregroundStyle(on ? Color.black : Palette.ink.opacity(0.85))
            .padding(.horizontal, inset).frame(height: height)
            .background(Capsule().fill(on ? Color.white : hover ? Palette.hover : Palette.faint))
            .contentShape(Capsule()).onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct Chip: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = .white
    let new: Int, count: Int
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(on ? Color.black : tint)
                }
                Text(title).font(.system(size: 13, weight: .semibold))
                if new > 0 {
                    Text("\(new)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(on ? Color(red: 0.1, green: 0.35, blue: 0.9) : Palette.blue)
                }
            }
            .modifier(ChipStyle(on: on, height: 30, inset: 8)).opacity(count == 0 && !on ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .help("\(count.formatted()) models" + (new > 0 ? ", \(new) unread" : ""))
        .accessibilityLabel(title).accessibilityValue(new > 0 ? "\(new) unread" : "").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The minimum number of followers, always visible because it hides most uploads.
struct FollowersMenu: View {
    @Binding var minimum: Int
    var marksChange = true

    var body: some View {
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
            .modifier(ChipStyle(on: marksChange && minimum != Store.defaultFollowers))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help(minimum == 0 ? "Every upload" : "Accounts with \(minimum.formatted())+ followers on Hugging Face, and any model with \(Store.popularLikes)+ likes")
    }

    static func label(_ n: Int) -> String { n == 0 ? "Everyone" : "\(n.formatted())+ followers" }
}

struct Toggle2: View {
    let title: String
    let symbol: String
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark" : symbol).font(.system(size: 10, weight: .bold)).frame(width: 13)
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .modifier(ChipStyle(on: on))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Segments<T: Hashable & Identifiable>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T) -> String
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { o in
                let on = o == selection
                Button { selection = o } label: {
                    Text(label(o)).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(on ? Palette.ink : Palette.dim)
                        .padding(.horizontal, 11).frame(height: 26)
                        .background { if on { Capsule().fill(Palette.hover).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.faint))
        .animation(.spring(duration: 0.25), value: selection)
        .fixedSize()
    }
}

struct TextButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hover ? Palette.ink : Palette.ink.opacity(0.7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
