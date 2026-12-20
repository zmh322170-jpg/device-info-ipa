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
                .tabItem { Label("设备信息", systemImage: "iphone") }
            HardwareView()
                .tabItem { Label("硬件", systemImage: "cpu") }
            SensorView()
                .tabItem { Label("传感器", systemImage: "gyroscope") }
            NetworkView()
                .tabItem { Label("网络", systemImage: "network") }
            NavigationStack { ChargingDashboardView() }
                .tabItem { Label("充电", systemImage: "bolt.fill") }
        }
    }
}

// MARK: - 硬件页签

struct HardwareView: View {
    @StateObject private var cpu = CPUUsageManager()
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        cpuHeroCard
                        processorSection
                        memorySection
                        thermalSection
                    }
                    .padding(16)
                    .id(refreshID)
                }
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
        .onAppear { cpu.start() }
        .onDisappear { cpu.stop() }
    }

    private var cpuHeroCard: some View {
        HStack(spacing: 18) {
            cpuRing
            VStack(alignment: .leading, spacing: 4) {
                Text("CPU 占用率")
                    .font(.title2.bold())
                Text("\(ProcessInfo.processInfo.processorCount) 核 · 活跃 \(ProcessInfo.processInfo.activeProcessorCount) 核")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("热状态：\(DeviceInfo.thermalStateText)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .glassCard(cornerRadius: 28, tint: .indigo.opacity(0.25))
    }

    private var cpuRing: some View {
        let usage = cpu.usagePercent ?? 0
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 9)
            Circle()
                .trim(from: CGFloat(0),
                      to: CGFloat(min(max(usage / 100, 0), 1)))
                .stroke(usage > 80 ? Color.red : Color.teal,
                        style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: usage)
            VStack(spacing: 0) {
                Text(cpu.usagePercent == nil
                     ? "--" : String(format: "%.0f%%", usage))
                    .font(.headline).monospacedDigit()
                Image(systemName: "cpu")
                    .font(.caption).foregroundStyle(.teal)
            }
        }
        .frame(width: 80, height: 80)
    }

    private var processorSection: some View {
        GlassSection(title: "处理器", icon: "cpu") {
            GlassRow(icon: "cpu", title: "CPU 核心数",
                     value: "\(ProcessInfo.processInfo.processorCount) 核",
                     tint: .blue)
            GlassDivider()
            GlassRow(icon: "cpu", title: "活跃核心数",
                     value: "\(ProcessInfo.processInfo.activeProcessorCount) 核",
                     tint: .indigo)
            if let usage = cpu.usagePercent {
                GlassDivider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("CPU 占用率").font(.subheadline)
                        Spacer()
                        Text(String(format: "%.1f%%", usage))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    ProgressView(value: min(max(usage / 100, 0), 1))
                        .tint(usage > 80 ? .red : .teal)
                }
                .padding(.vertical, 3)
            }
        }
    }

    private var memorySection: some View {
        GlassSection(title: "内存", icon: "memorychip") {
            GlassRow(icon: "memorychip", title: "内存总量",
                     value: DeviceInfo.memoryText, tint: .teal)
            if DeviceInfo.availableMemoryText != "未知" {
                GlassDivider()
                GlassRow(icon: "memorychip", title: "可用内存（估算）",
                         value: DeviceInfo.availableMemoryText, tint: .mint)
            }
        }
    }

    private var thermalSection: some View {
        GlassSection(title: "散热", icon: "thermometer.medium") {
            GlassRow(icon: "thermometer.medium", title: "热状态",
                     value: DeviceInfo.thermalStateText, tint: .orange)
        }
    }
}

struct DeviceInfoView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var network = NetworkMonitor()
    @StateObject private var publicIP = PublicIPManager()
    @State private var refreshID = UUID()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        headerCard
                        deviceSection
                        BatteryChargingSection()
                        networkSection
                        storageSection
                        screenSection
                        systemSection
                        copyButton
                    }
                    .padding(16)
                }
                .id(refreshID)
            }
            .glassPageBackground()
            .navigationTitle("设备信息")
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

    private var headerCard: some View {
        HStack(spacing: 18) {
            batteryRing
            VStack(alignment: .leading, spacing: 4) {
                Text(DeviceInfo.modelName)
                    .font(.title2.bold())
                Text("标识 \(DeviceInfo.machineIdentifier)")
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("\(DeviceInfo.batteryStateText) · \(network.connectionText)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
        .glassCard(cornerRadius: 28, tint: .teal.opacity(0.25))
    }

    private var batteryRing: some View {
        let level = DeviceInfo.batteryLevelValue
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 9)
            Circle()
                .trim(from: CGFloat(0), to: CGFloat(max(level, 0)))
                .stroke(batteryColor(level), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(level >= 0 ? "\(Int((level * 100).rounded()))%" : "--")
                    .font(.headline).monospacedDigit()
                Image(systemName: DeviceInfo.isCharging ? "bolt.fill" : "battery.100")
                    .font(.caption).foregroundStyle(batteryColor(level))
            }
        }
        .frame(width: 80, height: 80)
    }

    private func batteryColor(_ level: Float) -> Color {
        if DeviceInfo.isCharging { return .green }
        if level < 0 { return .secondary }
        if level <= 0.2 { return .red }
        if level <= 0.5 { return .orange }
        return .green
    }

    private var deviceSection: some View {
        GlassSection(title: "设备", icon: "iphone") {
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

    private var networkSection: some View {
        GlassSection(title: "网络", icon: "wifi") {
            GlassRow(icon: "wifi", title: "连接类型", value: network.connectionText, tint: .blue)
            if let wifiIP = DeviceInfo.ipAddress(interface: "en0") {
                GlassDivider()
                GlassRow(icon: "network", title: "Wi-Fi IP", value: wifiIP, tint: .teal)
            }
            if let cellIP = DeviceInfo.ipAddress(interface: "pdp_ip0") {
                GlassDivider()
                GlassRow(icon: "antenna.radiowaves.left.and.right", title: "蜂窝 IP", value: cellIP, tint: .green)
            }
            if DeviceInfo.radioTechText != "未知" {
                GlassDivider()
                GlassRow(icon: "cellularbars", title: "蜂窝网络", value: DeviceInfo.radioTechText, tint: .mint)
            }
            if network.isExpensive {
                GlassDivider()
                GlassRow(icon: "exclamationmark.triangle", title: "计费网络", value: "是（流量可能计费）", tint: .orange)
            }
            if network.isConstrained {
                GlassDivider()
                GlassRow(icon: "tortoise", title: "低数据模式", value: "已开启", tint: .yellow)
            }
            GlassDivider()
            if let ip = publicIP.ip {
                GlassRow(icon: "globe", title: "公网 IP", value: ip, tint: .indigo)
                if let location = publicIP.locationText {
                    GlassDivider()
                    GlassRow(icon: "mappin.and.ellipse", title: "IP 归属地", value: location, tint: .pink)
                }
                if let org = publicIP.orgText {
                    GlassDivider()
                    GlassRow(icon: "building.2", title: "IP 运营商", value: org, tint: .purple)
                }
            } else {
                GlassRow(icon: "globe", title: "公网 IP", value: publicIP.statusText, tint: .indigo)
            }
            Button { publicIP.fetch() } label: {
                Label(publicIP.loading ? "获取中…" : "获取公网 IP 与归属地", systemImage: "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.teal)
            .disabled(publicIP.loading)
            .padding(.top, 4)
        }
    }

    private var storageSection: some View {
        GlassSection(title: "存储", icon: "internaldrive",
                     footer: "可用空间按系统「重要用途」口径计算，与设置里显示接近。") {
            GlassRow(icon: "internaldrive", title: "总容量", value: DeviceInfo.totalStorageText, tint: .blue)
            GlassDivider()
            GlassRow(icon: "internaldrive", title: "可用空间", value: DeviceInfo.freeStorageText, tint: .green)
            GlassDivider()
            GlassRow(icon: "internaldrive", title: "已用空间", value: DeviceInfo.usedStorageText, tint: .orange)
            GlassDivider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("使用率").font(.subheadline)
                    Spacer()
                    Text(DeviceInfo.storageUsageText)
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                }
                ProgressView(value: DeviceInfo.storageUsageFraction)
                    .tint(DeviceInfo.storageUsageFraction > 0.9 ? .red : .teal)
            }
            .padding(.vertical, 3)
        }
    }

    private var screenSection: some View {
        GlassSection(title: "屏幕", icon: "rectangle.inset.filled") {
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

    private var systemSection: some View {
        GlassSection(title: "系统", icon: "gearshape.2") {
            GlassRow(icon: "clock", title: "已运行时间", value: DeviceInfo.uptimeText, tint: .blue)
            GlassDivider()
            GlassRow(icon: "globe", title: "语言", value: DeviceInfo.languageText, tint: .teal)
            GlassDivider()
            GlassRow(icon: "map", title: "地区", value: DeviceInfo.regionText, tint: .green)
            GlassDivider()
            GlassRow(icon: "clock.badge", title: "时区", value: DeviceInfo.timeZoneText, tint: .indigo)
        }
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = DeviceInfo.allInfoText(network: network.connectionText)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
        } label: {
            Label(copied ? "已复制" : "一键复制全部信息",
                  systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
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
