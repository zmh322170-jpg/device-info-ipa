import SwiftUI
import UIKit
import Network
import CoreTelephony
import Darwin

// MARK: - 网络监听

final class NetworkMonitor: ObservableObject {
    @Published var connectionText = "检测中…"
    @Published var isExpensive = false
    @Published var isConstrained = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "deviceinfo.network")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let text: String
            if path.status != .satisfied {
                text = "无网络"
            } else if path.usesInterfaceType(.wifi) {
                text = "Wi-Fi"
            } else if path.usesInterfaceType(.cellular) {
                text = "蜂窝数据"
            } else if path.usesInterfaceType(.wiredEthernet) {
                text = "有线网络"
            } else {
                text = "其他"
            }
            DispatchQueue.main.async {
                self?.connectionText = text
                self?.isExpensive = path.isExpensive
                self?.isConstrained = path.isConstrained
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}

// MARK: - 界面

struct ContentView: View {
    var body: some View {
        TabView {
            DeviceInfoView()
                .tabItem {
                    Label("设备信息", systemImage: "iphone")
                }
            SensorView()
                .tabItem {
                    Label("传感器", systemImage: "gyroscope")
                }
            NetworkView()
                .tabItem {
                    Label("网络", systemImage: "network")
                }
        }
    }
}

struct DeviceInfoView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var network = NetworkMonitor()
    @StateObject private var publicIP = PublicIPManager()
    @StateObject private var cpu = CPUUsageManager()
    @State private var refreshID = UUID()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                headerSection
                deviceSection
                BatteryChargingSection()
                networkSection
                storageSection
                screenSection
                hardwareSection
                systemSection
                accessibilitySection
                copySection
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
            refreshID = UUID()
            cpu.start()
        }
        .onDisappear {
            cpu.stop()
        }
    }

    // MARK: 顶部大卡片

    private var headerSection: some View {
        Section {
            HStack(spacing: 16) {
                batteryRing
                VStack(alignment: .leading, spacing: 4) {
                    Text(DeviceInfo.modelName)
                        .font(.title3.bold())
                    Text("标识 \(DeviceInfo.machineIdentifier)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(DeviceInfo.batteryStateText) · \(network.connectionText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 8)
        }
    }

    private var batteryRing: some View {
        let level = DeviceInfo.batteryLevelValue
        return ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.2), lineWidth: 8)
            Circle()
                .trim(from: CGFloat(0), to: CGFloat(max(level, 0)))
                .stroke(batteryColor(level), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(level >= 0 ? "\(Int((level * 100).rounded()))%" : "--")
                    .font(.headline)
                Image(systemName: DeviceInfo.isCharging ? "bolt.fill" : "battery.100")
                    .font(.caption)
                    .foregroundStyle(batteryColor(level))
            }
        }
        .frame(width: 76, height: 76)
    }

    private func batteryColor(_ level: Float) -> Color {
        if DeviceInfo.isCharging { return .green }
        if level < 0 { return .secondary }
        if level <= 0.2 { return .red }
        if level <= 0.5 { return .orange }
        return .green
    }

    // MARK: 分组

    private var deviceSection: some View {
        Section("设备") {
            row("iphone", "设备名称", UIDevice.current.name)
            row("iphone.gen3", "型号", DeviceInfo.modelName)
            row("barcode", "型号标识", DeviceInfo.machineIdentifier)
            row("gearshape", "系统", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
            if DeviceInfo.orientationText != "未知" {
                row("rotate.right", "朝向", DeviceInfo.orientationText)
            }
        }
    }

    private var networkSection: some View {
        Section("网络") {
            row("wifi", "连接类型", network.connectionText)
            if let wifiIP = DeviceInfo.ipAddress(interface: "en0") {
                row("network", "Wi-Fi IP", wifiIP)
            }
            if let cellIP = DeviceInfo.ipAddress(interface: "pdp_ip0") {
                row("antenna.radiowaves.left.and.right", "蜂窝 IP", cellIP)
            }
            if DeviceInfo.radioTechText != "未知" {
                row("cellularbars", "蜂窝网络", DeviceInfo.radioTechText)
            }
            if network.isExpensive {
                row("exclamationmark.triangle", "计费网络", "是（流量可能计费）")
            }
            if network.isConstrained {
                row("tortoise", "低数据模式", "已开启")
            }
            if let ip = publicIP.ip {
                row("globe", "公网 IP", ip)
                if let location = publicIP.locationText {
                    row("mappin.and.ellipse", "IP 归属地", location)
                }
                if let org = publicIP.orgText {
                    row("building.2", "IP 运营商", org)
                }
            } else {
                row("globe", "公网 IP", publicIP.statusText)
            }
            Button {
                publicIP.fetch()
            } label: {
                Label(publicIP.loading ? "获取中…" : "获取公网 IP 与归属地",
                      systemImage: "arrow.down.circle")
            }
            .disabled(publicIP.loading)
        }
    }

    private var storageSection: some View {
        Section {
            row("internaldrive", "总容量", DeviceInfo.totalStorageText)
            row("internaldrive", "可用空间", DeviceInfo.freeStorageText)
            row("internaldrive", "已用空间", DeviceInfo.usedStorageText)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("使用率", systemImage: "chart.pie")
                    Spacer()
                    Text(DeviceInfo.storageUsageText)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: DeviceInfo.storageUsageFraction)
                    .tint(DeviceInfo.storageUsageFraction > 0.9 ? .red : .accentColor)
            }
        } header: {
            Text("存储")
        } footer: {
            Text("可用空间按系统「重要用途」口径计算，与设置里显示接近。")
        }
    }

    private var screenSection: some View {
        Section("屏幕") {
            row("rectangle.inset.filled", "分辨率", DeviceInfo.screenResolutionText)
            row("rectangle", "逻辑尺寸", DeviceInfo.screenPointsText)
            row("magnifyingglass", "缩放倍率", DeviceInfo.screenScaleText)
            row("speedometer", "最高刷新率", "\(UIScreen.main.maximumFramesPerSecond) Hz")
            row("sun.max", "亮度", DeviceInfo.brightnessText)
            row("circle.lefthalf.filled", "外观", colorScheme == .dark ? "深色模式" : "浅色模式")
        }
    }

    private var hardwareSection: some View {
        Section("硬件") {
            row("memorychip", "内存总量", DeviceInfo.memoryText)
            if DeviceInfo.availableMemoryText != "未知" {
                row("memorychip", "可用内存（估算）", DeviceInfo.availableMemoryText)
            }
            row("cpu", "CPU 核心数", "\(ProcessInfo.processInfo.processorCount) 核")
            row("cpu", "活跃核心数", "\(ProcessInfo.processInfo.activeProcessorCount) 核")
            if let usage = cpu.usagePercent {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("CPU 占用率", systemImage: "gauge.with.dots.needle.50percent")
                        Spacer()
                        Text(String(format: "%.1f%%", usage))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ProgressView(value: usage / 100)
                        .tint(usage > 80 ? .red : .accentColor)
                }
            }
            row("thermometer.medium", "热状态", DeviceInfo.thermalStateText)
        }
    }

    private var systemSection: some View {
        Section("系统") {
            row("clock", "已运行时间", DeviceInfo.uptimeText)
            row("globe", "语言", DeviceInfo.languageText)
            row("map", "地区", DeviceInfo.regionText)
            row("clock.badge", "时区", DeviceInfo.timeZoneText)
        }
    }

    private var accessibilitySection: some View {
        Section("辅助功能") {
            row("speaker.wave.2", "旁白 VoiceOver", UIAccessibility.isVoiceOverRunning ? "已开启" : "未开启")
            row("figure.walk.motion", "减弱动态效果", UIAccessibility.isReduceMotionEnabled ? "已开启" : "未开启")
            row("bold", "粗体文本", UIAccessibility.isBoldTextEnabled ? "已开启" : "未开启")
            row("textformat.size", "字体大小", DeviceInfo.contentSizeText)
        }
    }

    private var copySection: some View {
        Section {
            Button {
                UIPasteboard.general.string = DeviceInfo.allInfoText(network: network.connectionText)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    copied = false
                }
            } label: {
                Label(copied ? "已复制" : "一键复制全部信息",
                      systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - 数据读取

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
        // 标识来源：EveryMac / IPSW 固件列表核对（2026-12）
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
            // iPhone 18 系列（2026 年只有 Pro / Pro Max / Duo）
            "iPhone19,2": "iPhone 18 Pro",
            "iPhone19,3": "iPhone 18 Pro Max",   // 美版
            "iPhone19,7": "iPhone 18 Pro Max",   // 国行/全球版
            "iPhone19,4": "iPhone Duo",
            // 模拟器
            "arm64": "模拟器",
            "x86_64": "模拟器"
        ]
        return map[machineIdentifier] ?? machineIdentifier
    }

    // MARK: 电池

    static var batteryLevelValue: Float {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return UIDevice.current.batteryLevel
    }

    static var batteryLevelText: String {
        let level = batteryLevelValue
        guard level >= 0 else { return "未知" }
        return "\(Int((level * 100).rounded()))%"
    }

    static var isCharging: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        return state == .charging || state == .full
    }

    static var batteryStateText: String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        switch UIDevice.current.batteryState {
        case .charging: return "充电中"
        case .full: return "已充满（仍连接电源）"
        case .unplugged: return "未充电"
        case .unknown: return "未知"
        @unknown default: return "未知"
        }
    }

    // MARK: 网络

    static func ipAddress(interface name: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            let ifName = String(cString: interface.ifa_name)
            if ifName == name,
               let addr = interface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: hostname)
                }
            }
            pointer = interface.ifa_next
        }
        return nil
    }

    static var carrierText: String {
        let info = CTTelephonyNetworkInfo()
        guard let providers = info.serviceSubscriberCellularProviders else {
            return "无 SIM / 未知"
        }
        let names = providers.values.compactMap { carrier -> String? in
            guard let name = carrier.carrierName,
                  !name.isEmpty, name != "--" else { return nil }
            return name
        }
        let unique = Array(Set(names)).sorted()
        return unique.isEmpty ? "无 SIM / 未知" : unique.joined(separator: "、")
    }

    static var radioTechText: String {
        let info = CTTelephonyNetworkInfo()
        guard let techs = info.serviceCurrentRadioAccessTechnology else {
            return "未知"
        }
        let mapped = Set(techs.values.map { tech -> String in
            switch tech {
            case CTRadioAccessTechnologyNR, CTRadioAccessTechnologyNRNSA:
                return "5G"
            case CTRadioAccessTechnologyLTE:
                return "4G LTE"
            case CTRadioAccessTechnologyWCDMA, CTRadioAccessTechnologyHSDPA,
                 CTRadioAccessTechnologyHSUPA, CTRadioAccessTechnologyCDMAEVDORev0,
                 CTRadioAccessTechnologyCDMAEVDORevA, CTRadioAccessTechnologyCDMAEVDORevB,
                 CTRadioAccessTechnologyeHRPD:
                return "3G"
            case CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyEdge,
                 CTRadioAccessTechnologyCDMA1x:
                return "2G"
            default:
                return tech
            }
        })
        return mapped.isEmpty ? "未知" : mapped.sorted().joined(separator: "、")
    }

    // MARK: 存储（重要用途口径，贴近系统设置）

    private static var volumeValues: URLResourceValues? {
        try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
    }

    private static var totalStorage: Int64 {
        Int64(volumeValues?.volumeTotalCapacity ?? 0)
    }

    private static var freeStorage: Int64 {
        volumeValues?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static var totalStorageText: String { formatBytes(totalStorage) }
    static var freeStorageText: String { formatBytes(freeStorage) }
    static var usedStorageText: String { formatBytes(max(totalStorage - freeStorage, 0)) }

    static var storageUsageFraction: Double {
        guard totalStorage > 0 else { return 0 }
        return min(max(Double(totalStorage - freeStorage) / Double(totalStorage), 0), 1)
    }

    static var storageUsageText: String {
        String(format: "%.1f%%", storageUsageFraction * 100)
    }

    // MARK: 屏幕

    static var screenResolutionText: String {
        let bounds = UIScreen.main.nativeBounds
        return "\(Int(bounds.width)) × \(Int(bounds.height))"
    }

    static var screenPointsText: String {
        let bounds = UIScreen.main.bounds
        return "\(Int(bounds.width)) × \(Int(bounds.height)) pt"
    }

    static var screenScaleText: String {
        let scale = UIScreen.main.nativeScale
        return scale == scale.rounded() ? "\(Int(scale))x" : String(format: "%.2fx", scale)
    }

    static var brightnessText: String {
        "\(Int((UIScreen.main.brightness * 100).rounded()))%"
    }

    // MARK: 硬件 / 内存

    static var memoryText: String {
        formatBytes(Int64(ProcessInfo.processInfo.physicalMemory))
    }

    static var availableMemoryText: String {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return "未知" }
        let pageSize = UInt64(vm_kernel_page_size)
        let availablePages = UInt64(stats.free_count)
            + UInt64(stats.inactive_count)
            + UInt64(stats.speculative_count)
        return formatBytes(Int64(availablePages * pageSize))
    }

    static var thermalStateText: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "正常"
        case .fair: return "轻微发热"
        case .serious: return "明显发热（可能降频）"
        case .critical: return "过热（已降频）"
        @unknown default: return "未知"
        }
    }

    // MARK: 系统

    static var orientationText: String {
        switch UIDevice.current.orientation {
        case .portrait: return "竖屏"
        case .portraitUpsideDown: return "倒置竖屏"
        case .landscapeLeft: return "横屏（左）"
        case .landscapeRight: return "横屏（右）"
        case .faceUp: return "平放朝上"
        case .faceDown: return "平放朝下"
        case .unknown: return "未知"
        @unknown default: return "未知"
        }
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

    static var languageText: String {
        Locale.preferredLanguages.first ?? "未知"
    }

    static var regionText: String {
        Locale.current.region?.identifier ?? Locale.current.identifier
    }

    static var timeZoneText: String {
        let zone = TimeZone.current
        let hours = zone.secondsFromGMT() / 3600
        let sign = hours >= 0 ? "+" : ""
        return "\(zone.identifier) (UTC\(sign)\(hours))"
    }

    static var contentSizeText: String {
        switch UIApplication.shared.preferredContentSizeCategory {
        case .extraSmall: return "特小"
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大（默认）"
        case .extraLarge: return "特大"
        case .extraExtraLarge: return "超大"
        case .extraExtraExtraLarge: return "极大"
        case .accessibilityMedium, .accessibilityLarge,
             .accessibilityExtraLarge, .accessibilityExtraExtraLarge,
             .accessibilityExtraExtraExtraLarge:
            return "辅助功能大字体"
        default: return UIApplication.shared.preferredContentSizeCategory.rawValue
        }
    }

    // MARK: 复制全部

    static func allInfoText(network: String) -> String {
        """
        设备信息
        设备名称：\(UIDevice.current.name)
        型号：\(modelName)（\(machineIdentifier)）
        系统：\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)
        电量：\(batteryLevelText)（\(batteryStateText)）
        低电量模式：\(ProcessInfo.processInfo.isLowPowerModeEnabled ? "已开启" : "未开启")
        连接类型：\(network)
        存储：总 \(totalStorageText)，可用 \(freeStorageText)，已用 \(usedStorageText)（\(storageUsageText)）
        屏幕：\(screenResolutionText)，\(UIScreen.main.maximumFramesPerSecond) Hz，亮度 \(brightnessText)
        内存：总 \(memoryText)，可用约 \(availableMemoryText)
        CPU：\(ProcessInfo.processInfo.processorCount) 核
        热状态：\(thermalStateText)
        已运行时间：\(uptimeText)
        语言/地区：\(languageText) / \(regionText)
        时区：\(timeZoneText)
        """
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
