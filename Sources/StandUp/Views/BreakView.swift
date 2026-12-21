import SwiftUI

struct BreakView: View {
    @ObservedObject var store: ReminderStore

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "figure.walk")
                    .font(.system(size: min(geometry.size.height * 0.12, 90), weight: .light))
                    .foregroundStyle(.teal)
                Text("该起身活动了")
                    .font(.system(size: min(geometry.size.width * 0.05, 52), weight: .semibold))
                Text(ElapsedClock.formatted(store.breakRemaining))
                    .font(.system(size: min(geometry.size.width * 0.12, 120), weight: .light, design: .rounded))
                    .monospacedDigit()
                    .accessibilityLabel("休息剩余 \(Int(ceil(store.breakRemaining))) 秒")
                Text("离开座位，走一走、伸展身体，让眼睛休息。")
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                ProgressView(value: store.breakDuration - store.breakRemaining, total: store.breakDuration)
                    .tint(.teal).frame(maxWidth: 380)
                Text("满 \(Int(store.breakDuration / 60)) 分钟后自动结束，开始下一轮久坐计时")
                    .font(.title3)
                Text("熄屏不影响休息倒计时")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}
