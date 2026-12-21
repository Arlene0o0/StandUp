import AppKit
import SwiftUI

@MainActor
final class SettingsWindowTracker {
    private var closeObservers: [ObjectIdentifier: NSObjectProtocol] = [:]
    private var isBreakPresentationActive = false

    func prepareToOpenSettings() {
        updateActivationPolicy(openingSettings: true)
    }

    func beginBreakPresentation() {
        isBreakPresentationActive = true
        updateActivationPolicy()
    }

    func endBreakPresentation() {
        isBreakPresentationActive = false
        updateActivationPolicy()
    }

    func register(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard closeObservers[id] == nil else { return }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.unregister(id) }
        }
        closeObservers[id] = observer
        updateActivationPolicy()
    }

    func stop() {
        for observer in closeObservers.values { NotificationCenter.default.removeObserver(observer) }
        closeObservers.removeAll()
    }

    private func unregister(_ id: ObjectIdentifier) {
        guard let observer = closeObservers.removeValue(forKey: id) else { return }
        NotificationCenter.default.removeObserver(observer)
        updateActivationPolicy()
    }

    private func updateActivationPolicy(openingSettings: Bool = false) {
        let policy: NSApplication.ActivationPolicy =
            isBreakPresentationActive || openingSettings || !closeObservers.isEmpty ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
}

struct SettingsWindowRegistration: NSViewRepresentable {
    let tracker: SettingsWindowTracker

    func makeNSView(context: Context) -> NSView {
        let view = SettingsWindowRegistrationView(frame: .zero)
        view.onWindowAvailable = { [weak tracker] window in tracker?.register(window) }
        return view
    }

    // 计时会频繁更新视图；不在此处重新登记已关闭但尚未销毁的窗口。
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class SettingsWindowRegistrationView: NSView {
    var onWindowAvailable: ((NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { onWindowAvailable?(window) }
    }
}
