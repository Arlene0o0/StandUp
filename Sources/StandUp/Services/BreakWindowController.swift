import AppKit
import CoreGraphics
import SwiftUI

private final class BreakPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performClose(_ sender: Any?) {}
    override func cancelOperation(_ sender: Any?) {}
}

@MainActor
final class BreakWindowController: NSObject, NSWindowDelegate {
    private let store: ReminderStore
    private var windows: [CGDirectDisplayID: BreakPanel] = [:]
    private var previousPresentation: NSApplication.PresentationOptions?
    private var keyboardMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var activationObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    init(store: ReminderStore) {
        self.store = store
        super.init()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.previousPresentation != nil else { return }
                // 菜单栏和 Dock 的显隐也会触发通知，只同步实际改变的屏幕。
                self.synchronizeWindows()
            }
        }
        let activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: NSApp, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.applyBreakPresentationIfActive() }
        }
        activationObservers.append(activationObserver)
        let deactivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.restoreCoverageAfterSwitch() }
        }
        activationObservers.append(deactivationObserver)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            let observer = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                Task { @MainActor in
                    // 忽略应用自身激活，防止恢复覆盖时再次触发激活循环。
                    if name == NSWorkspace.didActivateApplicationNotification,
                       let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       application.processIdentifier == ProcessInfo.processInfo.processIdentifier {
                        return
                    }
                    self?.restoreCoverageAfterSwitch()
                }
            }
            workspaceObservers.append(observer)
        }
    }

    @discardableResult
    func show() -> Bool {
        guard !NSScreen.screens.isEmpty else { return false }
        if previousPresentation != nil {
            let visible = !windows.isEmpty && windows.values.allSatisfy(\.isVisible)
            if !visible { hide() }
            return visible
        }
        previousPresentation = NSApp.presentationOptions
        synchronizeWindows()
        NSApp.activate(ignoringOtherApps: true)
        windows.keys.sorted().first.flatMap { windows[$0] }?.makeKeyAndOrderFront(nil)
        // 激活可能异步完成，前台确认通知会再次应用系统限制。
        applyBreakPresentationIfActive()
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 || event.modifierFlags.contains(.command) { return nil }
            return event
        }
        let visible = !windows.isEmpty && windows.values.allSatisfy(\.isVisible)
        if !visible { hide() }
        return visible
    }

    func hide() {
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
            self.keyboardMonitor = nil
        }
        for window in windows.values { retire(window) }
        windows.removeAll()
        if let previousPresentation {
            self.previousPresentation = nil
            NSApp.presentationOptions = previousPresentation
        }
    }

    func stop() {
        hide()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        for observer in activationObservers { NotificationCenter.default.removeObserver(observer) }
        activationObservers.removeAll()
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { workspace.removeObserver(observer) }
        workspaceObservers.removeAll()
    }

    private func restoreCoverageAfterSwitch() {
        guard previousPresentation != nil, store.isBreakActive, store.isOverlayVisible else { return }
        synchronizeWindows()
        // 仅在桌面或前台应用变化时恢复前台；复用覆盖面板，不切回旧桌面。
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        applyBreakPresentationIfActive()
        for window in windows.values { window.orderFrontRegardless() }
        if !windows.values.contains(where: { $0.isKeyWindow }) {
            windows.keys.sorted().first.flatMap { windows[$0] }?.makeKeyAndOrderFront(nil)
        }
    }

    private func applyBreakPresentationIfActive() {
        guard previousPresentation != nil, NSApp.isActive else { return }
        let options: NSApplication.PresentationOptions = [
            .hideDock, .hideMenuBar, .disableAppleMenu,
            .disableProcessSwitching, .disableHideApplication, .disableForceQuit
        ]
        if NSApp.presentationOptions != options { NSApp.presentationOptions = options }
    }

    private func synchronizeWindows() {
        let displays = NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, NSScreen)? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return (number.uint32Value, screen)
        }
        let displayIDs = Set(displays.map { $0.0 })
        let removedIDs = windows.keys.filter { !displayIDs.contains($0) }
        for id in removedIDs {
            if let window = windows.removeValue(forKey: id) { retire(window) }
        }
        for (id, screen) in displays {
            if let window = windows[id] {
                if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
                continue
            }
            let window = makeWindow(for: screen)
            windows[id] = window
            window.orderFrontRegardless()
        }
        // 只有原来的焦点窗口被移除时才重新设置焦点。
        if !removedIDs.isEmpty,
           !windows.values.contains(where: { $0.isKeyWindow }) {
            windows.keys.sorted().first.flatMap { windows[$0] }?.makeKeyAndOrderFront(nil)
        }
    }

    private func makeWindow(for screen: NSScreen) -> BreakPanel {
        let window = BreakPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false, screen: screen
        )
        window.setFrame(screen.frame, display: true)
        window.level = .screenSaver
        window.collectionBehavior = [
            .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary
        ]
        window.isFloatingPanel = true
        window.worksWhenModal = true
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.isMovable = false
        window.hidesOnDeactivate = false
        window.hasShadow = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: BreakView(store: store))
        return window
    }

    private func retire(_ window: BreakPanel) {
        window.delegate = nil
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { false }
}
