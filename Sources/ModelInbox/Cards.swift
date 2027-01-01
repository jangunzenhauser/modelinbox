import SwiftUI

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
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.card))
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

/// "Mark all read" can be taken back for a few seconds.
struct UndoCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        ZStack {
            if let n = store.undo?.count, n > 0 {
                HStack(spacing: 14) {
                    Text(n == 1 ? "1 model marked as read" : "\(n) models marked as read").font(.system(size: 12, weight: .medium)).monospacedDigit()
                    Button { store.undoMarkAll() } label: { Text("Undo").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.blue).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
                .foregroundStyle(Palette.ink.opacity(0.9))
                .padding(.horizontal, 18).frame(height: 38)
                .background(Capsule().fill(Palette.card)).overlay(Capsule().strokeBorder(.white.opacity(0.1)))
                .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: store.undo == nil)
    }
}
