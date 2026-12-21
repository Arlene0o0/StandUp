import CoreAudio
import CoreMediaIO
import Foundation

struct MediaUsage {
    var microphoneBusy = false
    var cameraBusy = false
    var detectionUnavailable = false

    var shouldDefer: Bool { microphoneBusy || cameraBusy || detectionUnavailable }

    var description: String {
        if microphoneBusy && cameraBusy { return "麦克风和摄像头使用中，提醒延后" }
        if microphoneBusy { return "麦克风使用中，提醒延后" }
        if cameraBusy { return "摄像头使用中，提醒延后" }
        if detectionUnavailable { return "设备状态暂不可读，提醒延后" }
        return "未检测到麦克风或摄像头占用"
    }
}

enum MediaUsageMonitor {
    // 只读取设备/进程状态，不创建采集会话，不读取音视频数据。
    static func sample() -> MediaUsage {
        var result = MediaUsage()
        let processes = audioObjects(
            object: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyProcessObjectList
        )
        if let processes {
            for process in processes {
                guard let running = audioValue(object: process, selector: kAudioProcessPropertyIsRunningInput)
                else {
                    result.detectionUnavailable = true
                    continue
                }
                if running != 0 { result.microphoneBusy = true }
            }
        } else {
            result.detectionUnavailable = true
        }

        guard let cameras = cameraObjects() else {
            result.detectionUnavailable = true
            return result
        }
        for camera in cameras {
            var address = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var value: UInt32 = 0
            var used: UInt32 = 0
            let status = CMIOObjectGetPropertyData(
                camera, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value
            )
            if status == noErr && used == MemoryLayout<UInt32>.size {
                if value != 0 { result.cameraBusy = true }
            } else {
                result.detectionUnavailable = true
            }
        }
        return result
    }

    private static func audioObjects(object: AudioObjectID, selector: AudioObjectPropertySelector) -> [AudioObjectID]? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size % UInt32(MemoryLayout<AudioObjectID>.size) == 0 else { return nil }
        if size == 0 { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = objects.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr, size % UInt32(MemoryLayout<AudioObjectID>.size) == 0,
              Int(size) / MemoryLayout<AudioObjectID>.size <= objects.count else { return nil }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func audioValue(object: AudioObjectID, selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    private static func cameraObjects() -> [CMIOObjectID]? {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr,
              size % UInt32(MemoryLayout<CMIOObjectID>.size) == 0 else { return nil }
        if size == 0 { return [] }
        var objects = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        let status = objects.withUnsafeMutableBytes {
            CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, $0.baseAddress!)
        }
        guard status == noErr, used <= size,
              used % UInt32(MemoryLayout<CMIOObjectID>.size) == 0 else { return nil }
        return Array(objects.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }
}
