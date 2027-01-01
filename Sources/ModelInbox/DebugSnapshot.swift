import SwiftUI

#if DEBUG
/// Renders windows to PNGs at 2x without ever showing them.
/// MODELINBOX_SNAPSHOT=/path.png: the main window, in the sizes for the README and the website.
/// MODELINBOX_SCENES=/folder: many states of the app, to look through after changes.
@MainActor
enum DebugSnapshot {
    static let single = ProcessInfo.processInfo.environment["MODELINBOX_SNAPSHOT"]
    static let folder = ProcessInfo.processInfo.environment["MODELINBOX_SCENES"]
    static var path: String? { single ?? folder }

    static func scheduleIfAsked() {
        guard path != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) else { exit(1) }
            let store = Store.shared
            w.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            if let folder { await shoot(w, "loading", 620, 700, folder) }
            if folder != nil, ProcessInfo.processInfo.environment["MODELINBOX_HOST"] != nil {
                try? await Task.sleep(for: .seconds(4)); await shoot(w, "offline", 620, 700, folder!); exit(0)
            }
            for _ in 0..<60 where store.loading || store.lastUpdated == nil { try? await Task.sleep(for: .seconds(0.5)) }
            if let single {
                w.makeFirstResponder(nil)
                for (size, suffix) in [((900.0, 700.0), ""), ((880, 550), "-mac"), ((640, 400), "-mac-narrow")] {
                    await shoot(w, single.split(separator: "/").last!.replacingOccurrences(of: ".png", with: suffix), size.0, size.1, (single as NSString).deletingLastPathComponent)
                }
            }
            if let folder { await scenes(w, store, folder) }
            exit(0)
        }
    }

    private static func scenes(_ w: NSWindow, _ s: Store, _ dir: String) async {
        s.clearFilters(); s.sort = .newest
        await shoot(w, "newest", 620, 1000, dir); await shoot(w, "wide", 1180, 700, dir); await shoot(w, "small", 620, 440, dir)
        // Two rows down, then the space bar marks that one as read. Nothing is opened.
        let second = s.snapshot.feed[1]
        for (code, c) in [(125, "\u{F701}"), (125, "\u{F701}"), (49, " ")] as [(UInt16, String)] {
            for t in [NSEvent.EventType.keyDown, .keyUp] {
                NSEvent.keyEvent(with: t, location: .zero, modifierFlags: code == 125 ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code).map(w.sendEvent)
            }
            try? await Task.sleep(for: .seconds(0.2))
        }
        print("focus: \(w.firstResponder.map { "\(type(of: $0))" } ?? "none")")
        print("keyboard: \(s.isNew(second) ? "NOT marked as read" : "marked as read")")
        await shoot(w, "keys", 620, 440, dir); s.setRead(second, false)
        s.sort = .trending; await shoot(w, "trending", 900, 700, dir)
        s.macReadyOnly = true; await shoot(w, "mac", 620, 700, dir)
        s.includeVariants = true; await shoot(w, "variants", 620, 700, dir); s.includeVariants = false
        s.macReadyOnly = false; s.category = .multi; await shoot(w, "category", 620, 700, dir)
        s.search = "nothing like this"; await shoot(w, "nothing", 620, 440, dir)
        s.clearFilters(); s.sort = .newest; s.markAllSeen(); s.unreadOnly = true; await shoot(w, "caughtup", 620, 440, dir)
        s.undoMarkAll(); s.unreadOnly = false
        for (name, v) in [("settings", AnyView(SettingsView())), ("about", AnyView(AboutView()))] {
            let x = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            x.isReleasedWhenClosed = false; x.contentView = NSHostingView(rootView: v.environment(s).preferredColorScheme(.dark)); x.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            let z = x.contentView!.fittingSize; await shoot(x, name, z.width, z.height, dir)
        }
        print("items \(s.items.count), without files \(s.items.filter { !$0.hasFiles }.count), Mac \(s.items.filter(s.runsOnMac).count), unread \(s.unreadCount)")
    }

    /// A window in the background has gray buttons; pictures for people show them in color.
    private static func lights(_ w: NSWindow, _ v: NSView, _ rep: NSBitmapImageRep) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (kind, c) in [(NSWindow.ButtonType.closeButton, NSColor(red: 1, green: 0.37, blue: 0.34, alpha: 1)), (.miniaturizeButton, NSColor(red: 1, green: 0.74, blue: 0.18, alpha: 1)), (.zoomButton, NSColor(red: 0.16, green: 0.79, blue: 0.25, alpha: 1))] {
            guard let b = w.standardWindowButton(kind) else { continue }
            var r = b.convert(b.bounds, to: v)
            if v.isFlipped { r.origin.y = v.bounds.height - r.maxY }
            let d = min(r.width, r.height)
            c.setFill(); NSBezierPath(ovalIn: NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func shoot(_ w: NSWindow, _ name: String, _ width: Double, _ height: Double, _ dir: String) async {
        w.setContentSize(NSSize(width: width, height: height))
        try? await Task.sleep(for: .seconds(0.7))
        guard let v = w.contentView?.superview else { return }
        let b = v.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = b.size
        v.cacheDisplay(in: b, to: rep)
        if single != nil { lights(w, v, rep) }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
    }
}
#endif
