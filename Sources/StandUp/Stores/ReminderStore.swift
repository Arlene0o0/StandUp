import AppKit
import Combine
import Foundation

@MainActor
final class ReminderStore: ObservableObject {
    @Published private(set) var settings: ReminderSettings
    @Published private(set) var workElapsed: TimeInterval
    @Published private(set) var breakDuration: TimeInterval
    @Published private(set) var breakRemaining: TimeInterval
    @Published private(set) var isBreakActive = false
    @Published private(set) var isOverlayVisible = false
    @Published private(set) var screenStatus = "正在读取屏幕状态"
    @Published private(set) var mediaUsage = MediaUsage()

    var onShowBreak: (() -> Bool)?
    var onHideBreak: (() -> Void)?
    private let defaults: UserDefaults
    private let screen = ScreenStateMonitor()
    private var timer: Timer?
    private var lastTick = ElapsedClock.now
    private var lastSave = ElapsedClock.now
    private var wasCounting = false
    private var continuousDeadline: TimeInterval?
    private static let elapsedKey = "reminder.workElapsed"
    private static let deadlineKey = "reminder.breakDeadline"
    private static let activeDurationKey = "reminder.activeBreakDuration"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let settings = ReminderSettings(defaults: defaults)
        self.settings = settings
        breakDuration = settings.breakSeconds
        breakRemaining = settings.breakSeconds
        let elapsed = defaults.double(forKey: Self.elapsedKey)
        workElapsed = elapsed.isFinite ? min(max(0, elapsed), settings.intervalSeconds) : 0
        // 未到期的休息继续执行；已到期的休息直接进入新一轮，不再弹窗。
        if let deadline = defaults.object(forKey: Self.deadlineKey) as? Date {
            // 旧版本没有本轮时长字段，按原有 5 分钟恢复；新版本使用开始时的快照。
            let legacyDuration = TimeInterval(ReminderSettings.defaultBreakMinutes * 60)
            let savedDuration = (defaults.object(forKey: Self.activeDurationKey) as? NSNumber)?.doubleValue ?? legacyDuration
            let durationRange = TimeInterval(ReminderSettings.breakRange.lowerBound * 60)...TimeInterval(ReminderSettings.breakRange.upperBound * 60)
            let duration = savedDuration.isFinite && durationRange.contains(savedDuration) ? savedDuration : legacyDuration
            let remaining = min(duration, max(0, deadline.timeIntervalSinceNow))
            if remaining > 0 {
                breakDuration = duration
                breakRemaining = remaining
                continuousDeadline = ElapsedClock.now + remaining
                isBreakActive = true
            } else {
                workElapsed = 0
                defaults.set(0.0, forKey: Self.elapsedKey)
                defaults.removeObject(forKey: Self.deadlineKey)
                defaults.removeObject(forKey: Self.activeDurationKey)
            }
        }
    }

    var isDue: Bool { workElapsed >= settings.intervalSeconds }
    var canFinishBreak: Bool { isBreakActive && breakRemaining <= 0 }
    var timeUntilBreak: TimeInterval { max(0, settings.intervalSeconds - workElapsed) }
    var statusText: String {
        if isBreakActive {
            if canFinishBreak { return "休息已结束，正在开始下一轮" }
            if mediaUsage.shouldDefer { return "休息计时继续，会议期间隐藏提示" }
            return "请离开座位活动，休息计时中"
        }
        if isDue && mediaUsage.shouldDefer { return "久坐时间已到，等待设备释放" }
        if isDue { return "久坐时间已到，等待屏幕恢复" }
        return screenStatus
    }

    func start() {
        guard timer == nil else { return }
        screen.onChange = { [weak self] in self?.tick() }
        screen.start()
        lastTick = ElapsedClock.now
        tick()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        screen.stop()
        persist()
        onHideBreak?()
    }

    func saveSettings(intervalMinutes: Int, breakMinutes: Int) {
        guard !isBreakActive else { return }
        tick()
        // tick 可能恰好触发休息，不能随后修改设置。
        guard !isBreakActive else { return }
        settings.save(intervalMinutes: intervalMinutes, breakMinutes: breakMinutes, defaults: defaults)
        breakDuration = settings.breakSeconds
        breakRemaining = settings.breakSeconds
        workElapsed = min(workElapsed, settings.intervalSeconds)
        persist()
        tick()
    }

    func beginManualBreak() {
        guard !isBreakActive else { return }
        tick()
        guard !isBreakActive, screen.allowsWorkTime, !mediaUsage.shouldDefer else { return }
        beginBreak()
    }

    func finishBreak() {
        // 自动完成也必须通过剩余时间校验，不能提前结束休息。
        guard canFinishBreak else { return }
        setOverlayVisible(false)
        isBreakActive = false
        continuousDeadline = nil
        breakDuration = settings.breakSeconds
        breakRemaining = settings.breakSeconds
        workElapsed = 0
        defaults.removeObject(forKey: Self.deadlineKey)
        defaults.removeObject(forKey: Self.activeDurationKey)
        lastTick = ElapsedClock.now
        wasCounting = screen.allowsWorkTime
        persist()
    }

    private func tick() {
        let now = ElapsedClock.now
        let delta = max(0, now - lastTick)
        lastTick = now
        // 通知用于及时响应，周期性快照负责修正漏收解锁/会话切换通知的旧状态。
        screen.refresh()
        let screenAllows = screen.allowsWorkTime
        if screen.consumeWorkTimeResetRequest(), !isBreakActive {
            // 解锁后的本次 tick 先清零，不补算锁屏前后的时间间隔。
            workElapsed = 0
            wasCounting = false
            persist()
            lastSave = now
        }
        if !isBreakActive && wasCounting && screenAllows {
            // 大段缺失的回调可能来自睡眠或主线程暂停，不补算为久坐。
            workElapsed = min(settings.intervalSeconds, workElapsed + min(delta, 2))
        }
        screenStatus = screen.statusText
        mediaUsage = MediaUsageMonitor.sample()

        if isBreakActive {
            breakRemaining = max(0, (continuousDeadline ?? now) - now)
            if canFinishBreak {
                finishBreak()
            } else {
                setOverlayVisible(screenAllows && !mediaUsage.shouldDefer)
            }
        } else if isDue && screenAllows && !mediaUsage.shouldDefer {
            beginBreak()
        }
        wasCounting = screenAllows && !isBreakActive
        if now - lastSave >= 10 {
            persist()
            lastSave = now
        }
    }

    private func beginBreak() {
        breakDuration = settings.breakSeconds
        breakRemaining = breakDuration
        // 先确认窗口已覆盖屏幕，再启动休息倒计时。
        guard onShowBreak?() == true else { return }
        let now = ElapsedClock.now
        continuousDeadline = now + breakDuration
        isBreakActive = true
        isOverlayVisible = true
        wasCounting = false
        persist()
    }

    private func setOverlayVisible(_ visible: Bool) {
        guard visible != isOverlayVisible else { return }
        if visible {
            isOverlayVisible = onShowBreak?() ?? false
        } else {
            isOverlayVisible = false
            onHideBreak?()
        }
    }

    private func persist() {
        defaults.set(workElapsed, forKey: Self.elapsedKey)
        // 用连续时钟计算剩余时间；日期仅供进程重新启动时恢复使用。
        if isBreakActive, let continuousDeadline {
            let remaining = max(0, continuousDeadline - ElapsedClock.now)
            defaults.set(breakDuration, forKey: Self.activeDurationKey)
            defaults.set(Date().addingTimeInterval(remaining), forKey: Self.deadlineKey)
        }
    }
}
