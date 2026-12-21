import Darwin
import Foundation

enum ElapsedClock {
    // 单调连续时钟包含系统睡眠时间，不受手动修改系统时间影响。
    private static let secondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()

    static var now: TimeInterval { Double(mach_continuous_time()) * secondsPerTick }

    static func formatted(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(ceil(seconds)))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
