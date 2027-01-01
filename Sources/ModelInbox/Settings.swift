import SwiftUI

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
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 18) {
            line("Notify me about new models", "Whatever your filters. Variants are left out.") {
                Switch(name: "Notify me about new models", on: store.notify) { v in Task { await store.setNotify(v) } }
            }
            line("From accounts with", store.notifyMinFollowers == 0 ? "Every upload. Expect dozens a day." : "Right after release. From smaller accounts once a model has \(Store.popularLikes) likes.") {
                FollowersMenu(minimum: $store.notifyMinFollowers, marksChange: false)
            }
            .disabled(!store.notify).opacity(store.notify ? 1 : 0.45)
            if store.permissionIssue == .denied {
                TextButton(title: "Allow notifications in System Settings…") { Notifier.openSystemSettings() }
            }
            Rectangle().fill(Palette.faint).frame(height: 1)
            line("Open at login", "Keeps checking in the background, every 30 minutes.") {
                Switch(name: "Open at login", on: login) { LoginItem.set($0); login = LoginItem.isOn }
            }
        }
        .padding(24).frame(width: 420)
        .background(Palette.bg.ignoresSafeArea())
    }

    private func line<V: View>(_ title: String, _ text: String, @ViewBuilder control: () -> V) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(text).font(.system(size: 11)).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
    }
}

/// The app's own switch, in the style of the chips.
struct Switch: View {
    let name: String
    let on: Bool
    let set: @MainActor (Bool) -> Void

    var body: some View {
        Button { set(!on) } label: {
            Capsule().fill(on ? Palette.blue : Palette.hover).frame(width: 40, height: 24)
                .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white.opacity(on ? 1 : 0.75)).padding(3) }
                .animation(.spring(duration: 0.22), value: on).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(name, isOn: Binding(get: { on }, set: { set($0) })) }
    }
}
