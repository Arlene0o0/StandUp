import AppKit
import CoreGraphics

@MainActor
final class ScreenStateMonitor {
    private var displaySleeping = false
    private var systemSleeping = false
    private var screenLocked = false
    private var lockStartedAt: TimeInterval?
    private var pendingWorkTimeReset = false
    private static let workTimeResetLockDuration: TimeInterval = 30 * 60
    private var sessionInactive = false
    private var screensaverActive = false
    private var screensaverEngineActive = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var onChange: (() -> Void)?

    var allowsWorkTime: Bool {
        !displaySleeping && !systemSleeping && !screenLocked
            && !sessionInactive && !screensaverActive && !screensaverEngineActive && hasAwakeDisplay
    }

    var statusText: String {
        if systemSleeping { return "系统睡眠，久坐计时暂停" }
        if screenLocked { return "屏幕锁定，久坐计时暂停" }
        if sessionInactive { return "当前用户会话未激活，久坐计时暂停" }
        if displaySleeping || !hasAwakeDisplay { return "屏幕关闭，久坐计时暂停" }
        if screensaverActive || screensaverEngineActive { return "屏幕保护中，久坐计时暂停" }
        return "屏幕正常显示，正在累计久坐时间"
    }

    func start() {
        guard observers.isEmpty else { return }
        refreshSnapshot()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.displaySleeping = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) {
            $0.displaySleeping = false
            $0.refreshSnapshot()
        }
        observe(workspace, NSWorkspace.willSleepNotification) { $0.systemSleeping = true }
        observe(workspace, NSWorkspace.didWakeNotification) {
            $0.systemSleeping = false
            $0.refreshSnapshot()
        }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) {
            $0.sessionInactive = false
            $0.refreshSnapshot()
        }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, Notification.Name("com.apple.screensaver.didstart")) {
            $0.screensaverActive = true
        }
        observe(distributed, Notification.Name("com.apple.screensaver.didstop")) {
            $0.screensaverActive = false
            $0.refreshSnapshot()
        }
        observe(distributed, Notification.Name("com.apple.screenIsLocked")) { $0.updateScreenLocked(true) }
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked")) {
            $0.updateScreenLocked(false)
            $0.screensaverActive = false
            $0.refreshSnapshot()
        }
        observe(workspace, NSWorkspace.didLaunchApplicationNotification) { $0.refreshSnapshot() }
        observe(workspace, NSWorkspace.didTerminateApplicationNotification) { $0.refreshSnapshot() }
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    func refresh() {
        refreshSnapshot()
    }

    func consumeWorkTimeResetRequest() -> Bool {
        let shouldReset = pendingWorkTimeReset
        pendingWorkTimeReset = false
        return shouldReset
    }

    private func updateScreenLocked(_ locked: Bool) {
        guard locked != screenLocked else { return }
        let now = ElapsedClock.now
        if locked {
            // 重复通知和每秒快照不会覆盖本次锁屏的开始时间。
            lockStartedAt = now
        } else {
            if let lockStartedAt, now - lockStartedAt > Self.workTimeResetLockDuration {
                pendingWorkTimeReset = true
            }
            lockStartedAt = nil
        }
        screenLocked = locked
    }

    // CGDisplayIsAsleep 同时覆盖应用启动时已熄屏以及多显示器的情况。
    private var hasAwakeDisplay: Bool {
        NSScreen.screens.contains { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return false }
            return CGDisplayIsAsleep(number.uint32Value) == 0
        }
    }

    private func refreshSnapshot() {
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool
            if let onConsole { sessionInactive = !onConsole }
            if let locked = session["CGSSessionScreenIsLocked"] as? Bool {
                updateScreenLocked(locked)
            } else if onConsole == true {
                // 活跃会话在解锁后可能不再提供锁定字段，不能一直保留旧的 true。
                updateScreenLocked(false)
            }
        }
        screensaverEngineActive = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.apple.ScreenSaver.Engine"
                || $0.bundleURL?.lastPathComponent == "ScreenSaverEngine.app"
        }
        // 进程与通知分别记录，既不覆盖现代屏保通知，也避免进程退出后仍暂停。
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        change: @escaping @MainActor (ScreenStateMonitor) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                change(self)
                self.onChange?()
            }
        }
        observers.append((center, token))
    }
}
