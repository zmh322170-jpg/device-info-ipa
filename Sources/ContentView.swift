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
    @Published var gatewayText: String?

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
            let gateway = path.gateways.compactMap { endpoint -> String? in
                if case let .hostPort(host, _) = endpoint {
                    var text = "\(host)"
                    if let pct = text.firstIndex(of: "%") {
                        text = String(text[..<pct])
                    }
                    // 只留 IPv4 网关，IPv6 网关不展示
                    return text.contains(".") && !text.contains(":") ? text : nil
                }
                return nil
            }.first
            DispatchQueue.main.async {
                self?.connectionText = text
                self?.isExpensive = path.isExpensive
                self?.isConstrained = path.isConstrained
                self?.gatewayText = gateway
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}

// MARK: - 界面

struct ContentView: View {
    @State private var selection = 0
    var body: some View {
        // 只保留当前页存活：切走的页面定时器/传感器全部停掉，避免多页叠加掉帧
        TabView(selection: $selection) {
            Group { if selection == 0 { DashboardView() } else { Color.clear } }
                .tabItem { Label("总览", systemImage: "square.grid.2x2") }.tag(0)
            Group { if selection == 1 { HardwareView() } else { Color.clear } }
                .tabItem { Label("硬件", systemImage: "cpu") }.tag(1)
            Group { if selection == 2 { SensorView() } else { Color.clear } }
                .tabItem { Label("传感器", systemImage: "gyroscope") }.tag(2)
            Group { if selection == 3 { NetworkView() } else { Color.clear } }
                .tabItem { Label("网络", systemImage: "network") }.tag(3)
            Group { if selection == 4 { ToolsView() } else { Color.clear } }
                .tabItem { Label("工具", systemImage: "wrench.and.screwdriver") }.tag(4)
        }
        .tint(DS.accent)
    }
}

// MARK: - 硬件页签

struct HardwareView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var cpu = CPUUsageManager()
    @StateObject private var chipPower = ChargingPowerManager()
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    cpuHeroCard
                    hardwareTiles
                    SpecsSection()
                    processorSection
                    memorySection
                    PerformanceSection()
                    BatteryDetailSection(power: chipPower)
                    storageSection
                    screenSection
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
                .id(refreshID)
            }
            .glassPageBackground()
            .navigationTitle("硬件")
            .toolbar {
                Button { refreshID = UUID() } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable { refreshID = UUID() }
        }
        .onAppear { cpu.start(); chipPower.start() }
        .onDisappear { cpu.stop(); chipPower.stop() }
    }

    private var cpuHeroCard: some View {
        let usage = cpu.usagePercent ?? 0
        return HStack(spacing: 18) {
            RingGauge(fraction: usage / 100,
                      centerText: cpu.usagePercent == nil
                          ? "--" : String(format: "%.0f%%", usage),
                      caption: "CPU 占用",
                      tint: usage > 80 ? .red : .blue,
                      size: 108, lineWidth: 10)
            VStack(alignment: .leading, spacing: 8) {
                Text("处理器")
                    .font(.system(size: 22, weight: .bold))
                Text("\(ProcessInfo.processInfo.processorCount) 核 · 活跃 \(ProcessInfo.processInfo.activeProcessorCount) 核")
                    .font(.subheadline).foregroundStyle(.secondary)
                StatusPill(text: "热状态 \(DeviceInfo.thermalStateText)",
                           icon: "thermometer.medium",
                           tint: DeviceInfo.thermalStateText == "正常" ? .green : .orange)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .glassCard()
    }

    private var hardwareTiles: some View {
        HStack(spacing: 10) {
            MetricTile(icon: "memorychip", label: "内存",
                       value: DeviceInfo.memoryText,
                       detail: DeviceInfo.availableMemoryText == "未知"
                           ? nil : "可用约 \(DeviceInfo.availableMemoryText)",
                       tint: .teal)
            MetricTile(icon: "internaldrive", label: "存储可用",
                       value: DeviceInfo.freeStorageText,
                       detail: "已用 \(DeviceInfo.storageUsageText)",
                       tint: .indigo)
            MetricTile(icon: "speedometer", label: "刷新率",
                       value: "\(UIScreen.main.maximumFramesPerSecond) Hz",
                       detail: DeviceInfo.screenResolutionText,
                       tint: .purple)
        }
    }

    private var processorSection: some View {
        GlassSection(title: "处理器", icon: "cpu", tint: .blue) {
            GlassRow(icon: "cpu", title: "CPU 核心数",
                     value: "\(ProcessInfo.processInfo.processorCount) 核",
                     tint: .blue)
            GlassDivider()
            GlassRow(icon: "cpu", title: "活跃核心数",
                     value: "\(ProcessInfo.processInfo.activeProcessorCount) 核",
                     tint: .indigo)
            if let usage = cpu.usagePercent {
                GlassDivider()
                BarGauge(label: "CPU 占用率",
                         valueText: String(format: "%.1f%%", usage),
                         fraction: usage / 100,
                         tint: usage > 80 ? .red : .blue)
            }
            GlassDivider()
            GlassRow(icon: "thermometer.medium", title: "系统热状态",
                     value: DeviceInfo.thermalStateText, tint: .orange)
            Text("CPU/GPU 温度 iOS 不公开给普通 App，这里只显示系统热状态，不编造度数。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var memorySection: some View {
        GlassSection(title: "内存", icon: "memorychip", tint: .teal) {
            GlassRow(icon: "memorychip", title: "内存总量",
                     value: DeviceInfo.memoryText, tint: .teal)
            if DeviceInfo.availableMemoryText != "未知" {
                GlassDivider()
                GlassRow(icon: "memorychip", title: "可用内存（估算）",
                         value: DeviceInfo.availableMemoryText, tint: .mint)
                GlassDivider()
                BarGauge(label: "内存占用（估算）",
                         valueText: DeviceInfo.memoryUsageText,
                         fraction: DeviceInfo.memoryUsageFraction,
                         tint: DeviceInfo.memoryUsageFraction > 0.9 ? .red : .teal)
            }
            Text("内存温度 iOS 不公开，不显示。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var storageSection: some View {
        GlassSection(title: "存储", icon: "internaldrive", tint: .indigo,
                     footer: "可用空间按系统「重要用途」口径计算，与设置里显示接近。") {
            GlassRow(icon: "internaldrive", title: "总容量", value: DeviceInfo.totalStorageText, tint: .blue)
            GlassDivider()
            GlassRow(icon: "internaldrive", title: "可用空间", value: DeviceInfo.freeStorageText, tint: .green)
            GlassDivider()
            GlassRow(icon: "internaldrive", title: "已用空间", value: DeviceInfo.usedStorageText, tint: .orange)
            if let temp = chipPower.info?.storageTemperatureC {
                GlassDivider()
                GlassRow(icon: "thermometer.medium", title: "存储温度",
                         value: String(format: "%.1f °C", temp), tint: .orange)
            }
            GlassDivider()
            BarGauge(label: "使用率",
                     valueText: DeviceInfo.storageUsageText,
                     fraction: DeviceInfo.storageUsageFraction,
                     tint: DeviceInfo.storageUsageFraction > 0.9 ? .red : .blue)
        }
    }

    private var screenSection: some View {
        GlassSection(title: "屏幕", icon: "rectangle.inset.filled", tint: .purple) {
            GlassRow(icon: "rectangle.inset.filled", title: "分辨率", value: DeviceInfo.screenResolutionText, tint: .purple)
            GlassDivider()
            GlassRow(icon: "rectangle", title: "逻辑尺寸", value: DeviceInfo.screenPointsText, tint: .indigo)
            GlassDivider()
            GlassRow(icon: "magnifyingglass", title: "缩放倍率", value: DeviceInfo.screenScaleText, tint: .blue)
            GlassDivider()
            GlassRow(icon: "speedometer", title: "最高刷新率", value: "\(UIScreen.main.maximumFramesPerSecond) Hz", tint: .cyan)
            GlassDivider()
            GlassRow(icon: "sun.max", title: "亮度", value: DeviceInfo.brightnessText, tint: .yellow)
            GlassDivider()
            GlassRow(icon: "circle.lefthalf.filled", title: "外观", value: colorScheme == .dark ? "深色模式" : "浅色模式", tint: .gray)
        }
    }

}

struct DeviceInfoView: View {
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    BatteryHeroCard()
                    deviceTiles
                    deviceSection
                    systemSection
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
                .id(refreshID)
            }
            .glassPageBackground()
            .navigationTitle("设备")
            .toolbar {
                Button { refreshID = UUID() } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable { refreshID = UUID() }
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshID = UUID()
        }
    }

    private var deviceTiles: some View {
        HStack(spacing: 10) {
            MetricTile(icon: "clock", label: "已运行",
                       value: DeviceInfo.uptimeText, tint: .blue)
            MetricTile(icon: "internaldrive", label: "存储可用",
                       value: DeviceInfo.freeStorageText,
                       detail: "已用 \(DeviceInfo.storageUsageText)",
                       tint: .indigo)
            MetricTile(icon: "memorychip", label: "内存",
                       value: DeviceInfo.memoryText, tint: .teal)
        }
    }

    private var deviceSection: some View {
        GlassSection(title: "设备", icon: "iphone", tint: .blue) {
            GlassRow(icon: "iphone", title: "设备名称", value: UIDevice.current.name, tint: .blue)
            GlassDivider()
            GlassRow(icon: "iphone.gen3", title: "型号", value: DeviceInfo.modelName, tint: .indigo)
            GlassDivider()
            GlassRow(icon: "barcode", title: "型号标识", value: DeviceInfo.machineIdentifier, tint: .purple)
            GlassDivider()
            GlassRow(icon: "gearshape", title: "系统", value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", tint: .gray)
            if DeviceInfo.orientationText != "未知" {
                GlassDivider()
                GlassRow(icon: "rotate.right", title: "朝向", value: DeviceInfo.orientationText, tint: .cyan)
            }
        }
    }

    private var systemSection: some View {
        GlassSection(title: "系统", icon: "gearshape.2", tint: .gray) {
            GlassRow(icon: "clock", title: "已运行时间", value: DeviceInfo.uptimeText, tint: .blue)
            GlassDivider()
            GlassRow(icon: "globe", title: "语言", value: DeviceInfo.languageText, tint: .teal)
            GlassDivider()
            GlassRow(icon: "map", title: "地区", value: DeviceInfo.regionText, tint: .green)
            GlassDivider()
            GlassRow(icon: "clock.badge", title: "时区", value: DeviceInfo.timeZoneText, tint: .indigo)
        }
    }

}


// MARK: - 设备页顶部电量环大卡片

struct BatteryHeroCard: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { _ in
            let level = DeviceInfo.batteryLevelValue
            let fraction = level >= 0 ? Double(level) : 0
            let tint: Color = fraction <= 0.2 ? .red
                : (DeviceInfo.isCharging ? .green : .blue)
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(DeviceInfo.modelName)
                        .font(.system(size: 24, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                    Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · \(DeviceInfo.machineIdentifier)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    HStack(spacing: 6) {
                        StatusPill(text: DeviceInfo.batteryStateText,
                                   icon: DeviceInfo.isCharging ? "bolt.fill" : "battery.100",
                                   tint: tint)
                        if ProcessInfo.processInfo.isLowPowerModeEnabled {
                            StatusPill(text: "低电量模式", icon: "battery.25",
                                       tint: .orange)
                        }
                    }
                }
                Spacer(minLength: 0)
                RingGauge(fraction: fraction,
                          centerText: DeviceInfo.batteryLevelText,
                          caption: "电量",
                          tint: tint,
                          size: 108, lineWidth: 10)
            }
            .padding(18)
            .glassCard()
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

    static var memoryUsageFraction: Double {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard total > 0, let avail = availableMemoryBytes else { return 0 }
        return min(max(1 - Double(avail) / total, 0), 1)
    }
    static var memoryUsageText: String {
        String(format: "%.0f%%", memoryUsageFraction * 100)
    }
    static var availableMemoryBytes: UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = UInt64(stats.free_count) + UInt64(stats.inactive_count)
            + UInt64(stats.speculative_count)
        return pages * UInt64(vm_kernel_page_size)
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
