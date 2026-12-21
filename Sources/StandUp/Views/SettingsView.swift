import AppKit
import SwiftUI

struct SettingsView: View {
    private static let appIcon: NSImage = {
        let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
        return icon ?? NSImage(systemSymbolName: "figure.walk.circle.fill", accessibilityDescription: "起身")
            ?? NSImage(size: NSSize(width: 48, height: 48))
    }()

    @ObservedObject var store: ReminderStore
    @State private var intervalMinutes = ReminderSettings.defaultIntervalMinutes
    @State private var breakMinutes = ReminderSettings.defaultBreakMinutes
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                Image(nsImage: Self.appIcon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("起身").font(.largeTitle.bold())
                    Text("让活动成为工作的一部分").foregroundStyle(.secondary)
                }
                Spacer()
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Text(store.isBreakActive ? "休息剩余" : "距离下次活动")
                        .foregroundStyle(.secondary)
                    Text(ElapsedClock.formatted(store.isBreakActive ? store.breakRemaining : store.timeUntilBreak))
                        .font(.system(size: 48, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Text(store.statusText).font(.callout)
                    Label(store.mediaUsage.description, systemImage: store.mediaUsage.shouldDefer ? "video.fill" : "checkmark.shield")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text("每累计 \(intervalMinutes) 分钟提醒一次")
                    Spacer(minLength: 12)
                    Stepper("提醒间隔", value: $intervalMinutes, in: ReminderSettings.intervalRange)
                        .labelsHidden()
                        .fixedSize()
                        .accessibilityValue("\(intervalMinutes) 分钟")
                }
                HStack(spacing: 12) {
                    Text("每次活动 \(breakMinutes) 分钟")
                    Spacer(minLength: 12)
                    Stepper("休息时长", value: $breakMinutes, in: ReminderSettings.breakRange)
                        .labelsHidden()
                        .fixedSize()
                        .accessibilityValue("\(breakMinutes) 分钟")
                }
                HStack(spacing: 12) {
                    Button {
                        store.saveSettings(intervalMinutes: intervalMinutes, breakMinutes: breakMinutes)
                        saved = !store.isBreakActive && store.settings.intervalMinutes == intervalMinutes
                            && store.settings.breakMinutes == breakMinutes
                    } label: {
                        Text("保存")
                            .frame(minWidth: 60)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("恢复默认") {
                        intervalMinutes = ReminderSettings.defaultIntervalMinutes
                        breakMinutes = ReminderSettings.defaultBreakMinutes
                        saved = false
                    }
                    .buttonStyle(.bordered)
                    .help("恢复为每 45 分钟提醒、每次休息 5 分钟，点击保存后生效")
                    Text("已保存")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .opacity(saved ? 1 : 0)
                        .accessibilityHidden(!saved)
                    Spacer(minLength: 12)
                    Button("现在活动 \(store.settings.breakMinutes) 分钟") { store.beginManualBreak() }
                        .buttonStyle(.bordered)
                        .disabled(store.mediaUsage.shouldDefer)
                }
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(store.isBreakActive)
            VStack(alignment: .leading, spacing: 8) {
                Label("屏保、熄屏、锁屏和睡眠期间不累计久坐时间", systemImage: "display")
                Label("麦克风或摄像头使用期间延后提醒", systemImage: "video")
                Label("提醒覆盖所有屏幕，满 \(store.settings.breakMinutes) 分钟后自动结束", systemImage: "rectangle.inset.filled")
                Label("休息期间可以熄屏，倒计时仍继续", systemImage: "moon")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(30).frame(width: 560)
        .onAppear {
            intervalMinutes = store.settings.intervalMinutes
            breakMinutes = store.settings.breakMinutes
        }
        .onChange(of: intervalMinutes) { _, _ in saved = false }
        .onChange(of: breakMinutes) { _, _ in saved = false }
    }
}
