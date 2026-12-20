import SwiftUI
import UIKit

struct ContentView: View {
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            List {
                Section("设备") {
                    row("设备名称", UIDevice.current.name)
                    row("型号", DeviceInfo.modelName)
                    row("型号标识", DeviceInfo.machineIdentifier)
                    row("系统", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                }
                Section("电池") {
                    row("电量", DeviceInfo.batteryLevelText)
                    row("状态", DeviceInfo.batteryStateText)
                }
                Section("存储") {
                    row("总容量", DeviceInfo.totalStorageText)
                    row("可用空间", DeviceInfo.freeStorageText)
                    row("已用空间", DeviceInfo.usedStorageText)
                }
                Section("屏幕") {
                    row("分辨率", DeviceInfo.screenResolutionText)
                    row("逻辑尺寸", DeviceInfo.screenPointsText)
                    row("缩放倍率", DeviceInfo.screenScaleText)
                    row("最高刷新率", "\(UIScreen.main.maximumFramesPerSecond) Hz")
                }
                Section("硬件") {
                    row("内存", DeviceInfo.memoryText)
                    row("CPU 核心数", "\(ProcessInfo.processInfo.processorCount) 核")
                    row("活跃核心数", "\(ProcessInfo.processInfo.activeProcessorCount) 核")
                }
                Section("运行") {
                    row("已运行时间", DeviceInfo.uptimeText)
                }
            }
            .id(refreshID)
            .navigationTitle("设备信息")
            .toolbar {
                Button {
                    refreshID = UUID()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable {
                refreshID = UUID()
            }
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

enum DeviceInfo {
    static var machineIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = Mirror(reflecting: systemInfo.machine)
        let identifier = machine.children.reduce(into: "") { result, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            result.append(String(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? "未知" : identifier
    }

    static var modelName: String {
        let map: [String: String] = [
            // iPhone 15 系列
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            // iPhone 16 系列
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,5": "iPhone 16e",
            // iPhone 17 系列
            "iPhone18,3": "iPhone 17",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,4": "iPhone Air",
            "iPhone18,5": "iPhone 17e",
            // iPhone 18 系列
            "iPhone19,1": "iPhone 18",
            "iPhone19,2": "iPhone 18 Plus",
            "iPhone19,3": "iPhone 18 Pro",
            "iPhone19,4": "iPhone 18 Pro Max",
            "iPhone19,5": "iPhone 18 Air",
            "iPhone19,6": "iPhone 18e",
            "iPhone19,7": "iPhone 18 Pro（国行）",
            "iPhone19,8": "iPhone 18 Pro Max（国行）",
            // 模拟器
            "arm64": "模拟器",
            "x86_64": "模拟器"
        ]
        return map[machineIdentifier] ?? machineIdentifier
    }

    static var batteryLevelText: String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        guard level >= 0 else { return "未知" }
        return "\(Int((level * 100).rounded()))%"
    }

    static var batteryStateText: String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        switch UIDevice.current.batteryState {
        case .charging: return "充电中"
        case .full: return "已充满"
        case .unplugged: return "未充电"
        case .unknown: return "未知"
        @unknown default: return "未知"
        }
    }

    private static var fileSystemAttributes: [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
    }

    private static var totalStorage: Int64 {
        (fileSystemAttributes?[.systemSize] as? NSNumber)?.int64Value ?? 0
    }

    private static var freeStorage: Int64 {
        (fileSystemAttributes?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    static var totalStorageText: String { formatBytes(totalStorage) }
    static var freeStorageText: String { formatBytes(freeStorage) }
    static var usedStorageText: String { formatBytes(max(totalStorage - freeStorage, 0)) }

    static var screenResolutionText: String {
        let bounds = UIScreen.main.nativeBounds
        return "\(Int(bounds.width)) × \(Int(bounds.height))"
    }

    static var screenPointsText: String {
        let bounds = UIScreen.main.bounds
        return "\(Int(bounds.width)) × \(Int(bounds.height)) pt"
    }

    static var screenScaleText: String {
        let scale = UIScreen.main.scale
        return scale == scale.rounded() ? "\(Int(scale))x" : String(format: "%.1fx", scale)
    }

    static var memoryText: String {
        formatBytes(Int64(ProcessInfo.processInfo.physicalMemory))
    }

    static var uptimeText: String {
        let total = Int(ProcessInfo.processInfo.systemUptime)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时 \(minutes) 分" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        return "\(minutes) 分"
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
