import SwiftUI
import UIKit
import Network
import Darwin

// MARK: - v4.1 功能
// 布局与功能思路借鉴成熟开源监测 App，实现为自写；
// 电池健康、悬浮网速、开源借鉴页已按用户决定删除。

// MARK: - 迷你曲线

struct Sparkline: View {
    let values: [Double]
    var tint: Color = .blue
    var body: some View {
        GeometryReader { geo in
            let points = Array(values.suffix(30))
            let maxV = max(points.max() ?? 1, 1)
            let minV = min(points.min() ?? 0, 0)
            let range = max(maxV - minV, 0.001)
            Path { path in
                guard points.count > 1 else { return }
                for (i, v) in points.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(points.count - 1)
                    let y = geo.size.height * (1 - CGFloat((v - minV) / range))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 36)
    }
}

// MARK: - 性能监测（FPS / CPU / 内存，1 秒发布一次）

final class PerformanceManager: NSObject, ObservableObject {
    @Published var fps: Double = 0
    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var footprintMB: Double?
    @Published var availableMB: Double?

    private var displayLink: CADisplayLink?
    private var frameCount = 0
    private var lastFPSDate = Date()
    private var timer: Timer?
    private let cpu = CPUUsageManager()

    func start() {
        guard timer == nil else { return }
        cpu.start()
        frameCount = 0
        lastFPSDate = Date()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    func stop() {
        displayLink?.invalidate(); displayLink = nil
        timer?.invalidate(); timer = nil
        cpu.stop()
    }

    @objc private func tick(_ link: CADisplayLink) {
        frameCount += 1
        let now = Date()
        let elapsed = now.timeIntervalSince(lastFPSDate)
        if elapsed >= 1 {
            let value = (Double(frameCount) / elapsed).rounded()
            if fps != value { fps = value }
            frameCount = 0
            lastFPSDate = now
        }
    }

    private func sample() {
        if let usage = cpu.usagePercent {
            cpuHistory.append(usage)
            if cpuHistory.count > 30 { cpuHistory.removeFirst(cpuHistory.count - 30) }
        }
        if let fp = Self.physFootprintBytes() {
            let mb = (Double(fp) / 1_000_000).rounded()
            if footprintMB != mb { footprintMB = mb }
            memHistory.append(mb)
            if memHistory.count > 30 { memHistory.removeFirst(memHistory.count - 30) }
        }
        if let available = Self.availableMemoryMB() {
            let rounded = available.rounded()
            if availableMB != rounded { availableMB = rounded }
        }
    }

    var cpuText: String {
        cpu.usagePercent.map { String(format: "%.0f%%", $0) } ?? "采样中…"
    }

    static func physFootprintBytes() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.phys_footprint
    }

    static func availableMemoryMB() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pageSize = Double(vm_kernel_page_size)
        let pages = Double(stats.free_count) + Double(stats.inactive_count)
            + Double(stats.speculative_count)
        return pages * pageSize / 1_000_000
    }
}

struct PerformanceSection: View {
    @StateObject private var perf = PerformanceManager()
    var body: some View {
        GlassSection(title: "实时性能", icon: "gauge.with.needle", tint: .red,
                     footer: "FPS 为本 App 界面刷新率；CPU 为全机占用；内存占用为本 App 物理占用。每秒更新一次。") {
            HStack(spacing: 10) {
                MetricTile(icon: "speedometer", label: "帧率",
                           value: perf.fps > 0 ? String(format: "%.0f FPS", perf.fps) : "采样中…",
                           detail: "屏幕上限 \(UIScreen.main.maximumFramesPerSecond) Hz", tint: .red)
                MetricTile(icon: "cpu", label: "CPU 占用", value: perf.cpuText, tint: .orange)
            }
            if perf.cpuHistory.count > 1 {
                Sparkline(values: perf.cpuHistory, tint: .orange)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "memorychip", label: "本 App 内存",
                           value: perf.footprintMB.map { String(format: "%.0f MB", $0) } ?? "采样中…",
                           tint: .teal)
                MetricTile(icon: "memorychip", label: "系统可用内存",
                           value: perf.availableMB.map { String(format: "%.0f MB", $0) } ?? "采样中…",
                           tint: .green)
            }
            if perf.memHistory.count > 1 {
                Sparkline(values: perf.memHistory, tint: .teal)
            }
        }
        .onAppear { perf.start() }
        .onDisappear { perf.stop() }
    }
}

// MARK: - 网络探针（无端口检测）

final class NetworkProbe: ObservableObject {
    @Published var output: [String] = []
    @Published var running = false

    func ping(host: String) {
        run(title: "TCP Ping \(host)") { [weak self] in
            for i in 1...4 {
                let start = Date()
                let ok = await Self.tcpConnect(host: host, port: 443, timeout: 3)
                let ms = Date().timeIntervalSince(start) * 1000
                self?.append(ok ? "第 \(i) 次：\(String(format: "%.0f", ms)) ms"
                             : "第 \(i) 次：超时/失败")
            }
        }
    }

    func dns(host: String) {
        run(title: "DNS 查询 \(host)") { [weak self] in
            let addresses = Array(Self.resolve(host: host).prefix(8))
            if addresses.isEmpty { self?.append("解析失败") }
            addresses.forEach { self?.append($0) }
        }
    }

    func httpTiming(urlText: String) {
        run(title: "HTTP 测时 \(urlText)") { [weak self] in
            let text = urlText.hasPrefix("http") ? urlText : "https://" + urlText
            guard let url = URL(string: text) else {
                self?.append("地址不对")
                return
            }
            let start = Date()
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                let (_, response) = try await URLSession.shared.data(for: request)
                let ms = Date().timeIntervalSince(start) * 1000
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                self?.append("状态码 \(code)，总耗时 \(String(format: "%.0f", ms)) ms")
            } catch {
                self?.append("请求失败：\(error.localizedDescription)")
            }
        }
    }

    private func run(title: String, work: @escaping () async -> Void) {
        guard !running else { return }
        running = true
        output = [title]
        Task {
            await work()
            await MainActor.run { self.running = false }
        }
    }

    private func append(_ line: String) {
        DispatchQueue.main.async {
            self.output.append(line)
            if self.output.count > 20 {
                self.output.removeFirst(self.output.count - 20)
            }
        }
    }

    static func tcpConnect(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: port) ?? 443,
                using: .tcp)
            let queue = DispatchQueue(label: "probe.tcp")
            var finished = false
            func finish(_ ok: Bool) {
                queue.async {
                    guard !finished else { return }
                    finished = true
                    connection.cancel()
                    continuation.resume(returning: ok)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    static func resolve(host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return []
        }
        defer { freeaddrinfo(result) }
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            if let addr = current.pointee.ai_addr {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, current.pointee.ai_addrlen,
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    if !addresses.contains(ip) { addresses.append(ip) }
                }
            }
            pointer = current.pointee.ai_next
        }
        return addresses
    }
}

struct NetworkProbeSection: View {
    @StateObject private var probe = NetworkProbe()
    @State private var host = "www.baidu.com"

    var body: some View {
        GlassSection(title: "网络探针", icon: "waveform.path.ecg", tint: .cyan,
                     footer: "Ping 为 TCP 连接测时（iOS 沙盒不给原始 ICMP）；路由追踪同理做不了。") {
            TextField("域名或 IP", text: $host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 10) {
                probeButton("Ping") { probe.ping(host: host) }
                probeButton("DNS") { probe.dns(host: host) }
                probeButton("HTTP 测时") { probe.httpTiming(urlText: host) }
            }
            if probe.running {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("探测中…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(Array(probe.output.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 14, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func probeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .disabled(probe.running || host.isEmpty)
    }
}

// MARK: - 工具页（检测 / 网络 / 电池分组）

struct ToolsView: View {
    @StateObject private var network = NetworkMonitor()
    @StateObject private var power = ChargingPowerManager()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    groupTitle("检测")
                    HardwareTestSection()
                    LevelSection()
                    NoiseSection()
                    diagnosticsSection
                    groupTitle("网络")
                    NetworkProbeSection()
                    groupTitle("电池")
                    BatteryDetailSection(power: power)
                    rawSensorLink
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
            }
            .glassPageBackground()
            .navigationTitle("工具")
        }
        .onAppear { power.start() }
        .onDisappear { power.stop() }
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }

    private var rawSensorLink: some View {
        GlassSection(title: "传感器原始清单", icon: "list.bullet.rectangle", tint: .orange,
                     footer: "全部温度探头键名和读数，核对 NAND、TQ0d 是否存在。") {
            NavigationLink {
                RawSensorListView()
            } label: {
                HStack {
                    Label("查看全部探头", systemImage: "thermometer.medium")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.accent)
        }
    }

    private var diagnosticsSection: some View {
        GlassSection(title: "诊断报告", icon: "doc.text.magnifyingglass", tint: .indigo,
                     footer: "一键复制全部设备信息，发给别人排查问题用。") {
            Button {
                UIPasteboard.general.string = DeviceInfo.allInfoText(
                    network: network.connectionText)
                copied = true
            } label: {
                Label(copied ? "已复制" : "复制全部设备信息",
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            ShareLink(item: DeviceInfo.allInfoText(network: network.connectionText)) {
                Label("分享诊断报告", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glass)
        }
    }
}

// MARK: - 总览（第一屏只留电量/温度/存储/内存/网速）

struct DashboardView: View {
    @StateObject private var traffic = RealtimeTrafficManager()
    @StateObject private var network = NetworkMonitor()
    @StateObject private var power = ChargingPowerManager()
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    BatteryHeroCard()
                    temperatureCard
                    storageCard
                    memoryCard
                    networkCard
                    deviceSummaryCard
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
                .id(refreshID)
            }
            .glassPageBackground()
            .navigationTitle("总览")
            .toolbar {
                Button { refreshID = UUID() } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable { refreshID = UUID() }
        }
        .onAppear { traffic.start(); power.start() }
        .onDisappear { traffic.stop(); power.stop() }
    }

    private var temperatureCard: some View {
        GlassSection(title: "温度", icon: "thermometer.medium", tint: .orange) {
            HStack(spacing: 10) {
                MetricTile(icon: "battery.100", label: "电池温度",
                           value: power.info?.batteryTemperatureC.map {
                               String(format: "%.1f °C", $0)
                           } ?? "读取中…",
                           tint: .orange)
                MetricTile(icon: "thermometer.medium", label: "系统热状态",
                           value: DeviceInfo.thermalStateText, tint: .red)
            }
            if let hotspot = power.info?.batteryHotspotC {
                GlassRow(icon: "thermometer.high", title: "电池热点",
                         value: String(format: "%.1f °C", hotspot), tint: .orange)
            }
        }
    }

    private var storageCard: some View {
        GlassSection(title: "存储", icon: "internaldrive", tint: .indigo) {
            BarGauge(label: "存储占用",
                     valueText: "\(DeviceInfo.usedStorageText) / \(DeviceInfo.totalStorageText) · \(DeviceInfo.storageUsageText)",
                     fraction: DeviceInfo.storageUsageFraction,
                     tint: DeviceInfo.storageUsageFraction > 0.9 ? .red : .indigo)
            GlassRow(icon: "internaldrive", title: "可用空间",
                     value: DeviceInfo.freeStorageText, tint: .green)
            if let temp = power.info?.storageTemperatureC {
                GlassRow(icon: "thermometer.medium", title: "存储温度",
                         value: String(format: "%.1f °C", temp), tint: .orange)
            }
        }
    }

    private var memoryCard: some View {
        GlassSection(title: "内存", icon: "memorychip", tint: .teal) {
            BarGauge(label: "内存占用（估算）",
                     valueText: "\(DeviceInfo.memoryUsageText) · 总 \(DeviceInfo.memoryText)",
                     fraction: DeviceInfo.memoryUsageFraction,
                     tint: DeviceInfo.memoryUsageFraction > 0.9 ? .red : .teal)
            if DeviceInfo.availableMemoryText != "未知" {
                GlassRow(icon: "memorychip", title: "可用内存（估算）",
                         value: DeviceInfo.availableMemoryText, tint: .mint)
            }
        }
    }

    private var networkCard: some View {
        GlassSection(title: "网速 · \(network.connectionText)",
                     icon: "network", tint: .cyan) {
            HStack(spacing: 10) {
                MetricTile(icon: "arrow.down.circle", label: "实时下载",
                           value: traffic.downloadText ?? "采样中…", tint: .green)
                MetricTile(icon: "arrow.up.circle", label: "实时上传",
                           value: traffic.uploadText ?? "采样中…", tint: .orange)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "antenna.radiowaves.left.and.right", label: "蜂窝制式",
                           value: DeviceInfo.radioTechText, tint: .blue)
                MetricTile(icon: "simcard", label: "运营商",
                           value: DeviceInfo.carrierText, tint: .indigo)
            }
        }
    }

    private var deviceSummaryCard: some View {
        GlassSection(title: "设备", icon: "iphone", tint: .blue) {
            GlassRow(icon: "iphone.gen3", title: "型号",
                     value: "\(DeviceInfo.modelName)（\(DeviceInfo.machineIdentifier)）",
                     tint: .indigo)
            GlassDivider()
            GlassRow(icon: "gearshape", title: "系统",
                     value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                     tint: .gray)
            GlassDivider()
            GlassRow(icon: "clock", title: "已运行",
                     value: DeviceInfo.uptimeText, tint: .blue)
        }
    }
}
