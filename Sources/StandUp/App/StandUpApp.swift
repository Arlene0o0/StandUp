import AppKit
import SwiftUI

@main
struct StandUpApp: App {
    @NSApplicationDelegateAdaptor(StandUpAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("起身 · 久坐提醒", id: "settings") {
            SettingsView(store: delegate.store)
                .background(SettingsWindowRegistration(tracker: delegate.settingsWindows))
        }
        .defaultSize(width: 560, height: 610)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appTermination) {
                QuitButton(store: delegate.store)
            }
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra("起身", systemImage: "figure.walk") {
            MenuBarContent(store: delegate.store, settingsWindows: delegate.settingsWindows)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class StandUpAppDelegate: NSObject, NSApplicationDelegate {
    let store = ReminderStore()
    let settingsWindows = SettingsWindowTracker()
    private var breakWindows: BreakWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        settingsWindows.prepareToOpenSettings()
        let controller = BreakWindowController(store: store)
        breakWindows = controller
        let tracker = settingsWindows
        store.onShowBreak = { [weak controller, weak tracker] in
            guard let controller, let tracker else { return false }
            tracker.beginBreakPresentation()
            guard controller.show() else {
                tracker.endBreakPresentation()
                return false
            }
            return true
        }
        store.onHideBreak = { [weak controller, weak tracker] in
            controller?.hide()
            tracker?.endBreakPresentation()
        }
        store.start()
        if !store.isBreakActive { NSApp.activate(ignoringOtherApps: true) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.isBreakActive ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        breakWindows?.stop()
        settingsWindows.stop()
    }

}

private struct QuitButton: View {
    @ObservedObject var store: ReminderStore
    var isMenuBarAction = false

    var body: some View {
        Button { NSApp.terminate(nil) } label: {
            if isMenuBarAction {
                MenuBarActionLabel(title: "退出起身")
            } else {
                Text("退出起身")
            }
        }
        .keyboardShortcut("q")
        .disabled(store.isBreakActive)
    }
}

private struct MenuBarContent: View {
    @ObservedObject var store: ReminderStore
    let settingsWindows: SettingsWindowTracker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.isBreakActive ? "休息剩余" : "下次提醒")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(ElapsedClock.formatted(store.isBreakActive ? store.breakRemaining : store.timeUntilBreak))
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text(store.statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
            }
            Divider()
            VStack(spacing: 6) {
                Button {
                    settingsWindows.prepareToOpenSettings()
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    MenuBarActionLabel(title: "打开设置")
                }
                .disabled(store.isBreakActive)
                Button { store.beginManualBreak() } label: {
                    MenuBarActionLabel(title: "现在活动 \(store.settings.breakMinutes) 分钟")
                }
                .disabled(store.isBreakActive || store.mediaUsage.shouldDefer)
                Divider()
                QuitButton(store: store, isMenuBarAction: true)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .padding(12)
        .frame(width: 248)
    }
}

private struct MenuBarActionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
    }
}
