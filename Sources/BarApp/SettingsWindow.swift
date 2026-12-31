import AppKit
import SwiftUI

/// Exists only while it is open, so SwiftUI's views do not stay in memory.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private(set) var window: NSWindow?

    init(model: SettingsModel) { self.model = model }

    func refresh() { if window != nil { model.refresh() } }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(model: model))
            host.sizingOptions = .preferredContentSize
            let new = NSWindow(contentViewController: host)
            new.styleMask = [.titled, .closable]
            new.title = "\(appName) 設定"
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.layoutIfNeeded()
            new.setContentSize(host.view.fittingSize)
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let area = screen?.visibleFrame {
                new.setFrameOrigin(NSPoint(x: area.midX - new.frame.width / 2, y: area.midY - new.frame.height / 2))
            }
            window = new
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
        returnMemory()
    }
}
