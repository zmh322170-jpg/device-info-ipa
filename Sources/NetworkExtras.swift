import SwiftUI
import Network
import Darwin

// MARK: - 全球网测速

struct SpeedNode: Identifiable {
    let id: String
    let name: String
    let downloadURL: String
    let latencyURL: String
}

struct SpeedResult {
    var latencyMs: Double?
    var mbps: Double?
    var failed = false
    var testing = false
}

final class SpeedTester: NSObject, ObservableObject, URLSessionDataDelegate {
    static let nodes: [SpeedNode] = [
        SpeedNode(id: "cn", name: "中国大陆（Cloudflare）",
                  downloadURL: "https://speed.cloudflare.com/__down?bytes=50000000",
                  latencyURL: "https://speed.cloudflare.com/__down?bytes=0"),
        SpeedNode(id: "hk", name: "香港",
                  downloadURL: "https://hkg.proof.ovh.net/files/10Mb.dat",
                  latencyURL: "https://hkg.proof.ovh.net/files/1Mb.dat"),
        SpeedNode(id: "jp", name: "日本东京",
                  downloadURL: "https://hnd-jp-ping.vultr.com/vultr.com.100MB.bin",
                  latencyURL: "https://hnd-jp-ping.vultr.com/"),
        SpeedNode(id: "sg", name: "新加坡",
                  downloadURL: "https://sgp-ping.vultr.com/vultr.com.100MB.bin",
                  latencyURL: "https://sgp-ping.vultr.com/"),
        SpeedNode(id: "us", name: "美国新泽西",
                  downloadURL: "https://nj-us-ping.vultr.com/vultr.com.100MB.bin",
                  latencyURL: "https://nj-us-ping.vultr.com/"),
        SpeedNode(id: "de", name: "德国法兰克福",
                  downloadURL: "https://fra-de-ping.vultr.com/vultr.com.100MB.bin",
                  latencyURL: "https://fra-de-ping.vultr.com/"),
    ]

    @Published var results: [String: SpeedResult] = [:]
    @Published var testingAll = false

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var receivedBytes: Int64 = 0
    private var downloadStart: Date?
    private var currentNode: SpeedNode?
    private var cancelled = false
    private let maxSeconds: TimeInterval = 8
    private let maxBytes: Int64 = 30 * 1024 * 1024

    func test(node: SpeedNode) {
        guard currentNode == nil else { return }
        cancelled = false
        run(node: node) { }
    }

    func testAll() {
        guard currentNode == nil, !testingAll else { return }
        cancelled = false
        testingAll = true
        runSequential(index: 0)
    }

    func stop() {
        cancelled = true
        task?.cancel()
        testingAll = false
    }

    private func runSequential(index: Int) {
        guard !cancelled, index < Self.nodes.count else {
            testingAll = false
            return
        }
        run(node: Self.nodes[index]) { [weak self] in
            self?.runSequential(index: index + 1)
        }
    }

    private func run(node: SpeedNode, completion: @escaping () -> Void) {
        currentNode = node
        results[node.id] = SpeedResult(testing: true)
        measureLatency(node: node) { [weak self] latency in
            guard let self, !self.cancelled else {
                self?.finish(node: node, completion: completion)
                return
            }
            self.results[node.id]?.latencyMs = latency
            self.download(node: node, completion: completion)
        }
    }

    private func finish(node: SpeedNode, completion: @escaping () -> Void) {
        results[node.id]?.testing = false
        currentNode = nil
        completion()
    }

    /// 延迟：请求小文件计时，取 2 次较小值
    private func measureLatency(node: SpeedNode,
                                completion: @escaping (Double?) -> Void) {
        guard let url = URL(string: node.latencyURL) else {
            completion(nil)
            return
        }
        var best: Double?
        var remaining = 2
        func attempt() {
            var request = URLRequest(url: url)
            request.timeoutInterval = 6
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let start = Date()
            URLSession.shared.dataTask(with: request) { _, response, error in
                let ms = Date().timeIntervalSince(start) * 1000
                DispatchQueue.main.async {
                    if error == nil, response != nil {
                        best = min(best ?? ms, ms)
                    }
                    remaining -= 1
                    if remaining > 0 {
                        attempt()
                    } else {
                        completion(best)
                    }
                }
            }.resume()
        }
        attempt()
    }

    private func download(node: SpeedNode, completion: @escaping () -> Void) {
        guard let url = URL(string: node.downloadURL) else {
            results[node.id]?.failed = true
            finish(node: node, completion: completion)
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        receivedBytes = 0
        downloadStart = nil
        pendingCompletion = completion
        task = session?.dataTask(with: request)
        task?.resume()
        // 限时：到时取消，按已下载字节算速度
        DispatchQueue.main.asyncAfter(deadline: .now() + maxSeconds + 2) { [weak self] in
            guard let self, self.currentNode?.id == node.id else { return }
            self.task?.cancel()
        }
    }

    private var pendingCompletion: (() -> Void)?

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive data: Data) {
        if downloadStart == nil { downloadStart = Date() }
        receivedBytes += Int64(data.count)
        if let start = downloadStart,
           Date().timeIntervalSince(start) >= maxSeconds
            || receivedBytes >= maxBytes {
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let node = currentNode else { return }
        let completion = pendingCompletion ?? { }
        pendingCompletion = nil
        if let start = downloadStart, receivedBytes > 100_000 {
            let seconds = max(Date().timeIntervalSince(start), 0.1)
            results[node.id]?.mbps = Double(receivedBytes) * 8 / seconds / 1_000_000
        } else {
            results[node.id]?.failed = true
        }
        session.invalidateAndCancel()
        self.session = nil
        self.task = nil
        finish(node: node, completion: completion)
    }
}

struct SpeedTestSection: View {
    @StateObject private var tester = SpeedTester()

    var body: some View {
        GlassSection(title: "全球网测速", icon: "speedometer", tint: .green,
                     footer: "每节点测延迟和下载速度（限时约 8 秒，最多下载约 30MB，蜂窝网络请注意流量）。节点为公开测速文件，国内节点走 Cloudflare。") {
            ForEach(SpeedTester.nodes) { node in
                if node.id != SpeedTester.nodes.first?.id { GlassDivider() }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(node.name).font(.system(size: 15, weight: .medium))
                        Text(resultText(node))
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(tester.results[node.id]?.failed == true ? .red : .secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button("测速") { tester.test(node: node) }
                        .buttonStyle(.glass)
                        .disabled(tester.results[node.id]?.testing == true || tester.testingAll)
                }
                .frame(minHeight: 36)
            }
            if tester.testingAll {
                Button(role: .destructive) { tester.stop() } label: {
                    Label("停止全部测速", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { tester.testAll() } label: {
                    Label("一键全测", systemImage: "globe")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
            if let fastest = fastestNode {
                GlassRow(icon: "hare", title: "最快节点", value: fastest, tint: .green)
            }
        }
        .onDisappear { tester.stop() }
    }

    private func resultText(_ node: SpeedNode) -> String {
        guard let result = tester.results[node.id] else { return "未测" }
        if result.testing { return "测速中…" }
        if result.failed { return "测速失败" }
        var parts: [String] = []
        if let ms = result.latencyMs { parts.append(String(format: "延迟 %.0f ms", ms)) }
        if let mbps = result.mbps { parts.append(String(format: "下载 %.1f Mbps", mbps)) }
        return parts.isEmpty ? "测速失败" : parts.joined(separator: " · ")
    }

    private var fastestNode: String? {
        let ranked = SpeedTester.nodes.compactMap { node -> (String, Double)? in
            guard let mbps = tester.results[node.id]?.mbps else { return nil }
            return (node.name, mbps)
        }.sorted { $0.1 > $1.1 }
        guard ranked.count >= 2, let top = ranked.first else { return nil }
        return "\(top.0)（\(String(format: "%.1f", top.1)) Mbps）"
    }
}

// MARK: - DNS 查询

final class DNSTool: ObservableObject {
    @Published var dnsResults: [String] = []
    @Published var dnsStatus = ""
    @Published var dnsLoading = false

    func lookupDNS(_ host: String) {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !dnsLoading else { return }
        dnsLoading = true
        dnsStatus = "查询中…"
        dnsResults = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = Array(Self.resolve(trimmed).prefix(8))
            DispatchQueue.main.async {
                guard let self else { return }
                self.dnsLoading = false
                self.dnsResults = results
                self.dnsStatus = results.isEmpty ? "解析失败" : "解析到 \(results.count) 个地址"
            }
        }
    }

    private static func resolve(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &info) == 0, let first = info else {
            return []
        }
        defer { freeaddrinfo(info) }
        var results: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            if let addr = current.pointee.ai_addr {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, current.pointee.ai_addrlen,
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    if !results.contains(ip) { results.append(ip) }
                }
            }
            pointer = current.pointee.ai_next
        }
        return results
    }
}

struct DNSSection: View {
    @StateObject private var tool = DNSTool()
    @State private var dnsHost = ""

    var body: some View {
        GlassSection(title: "DNS", icon: "magnifyingglass", tint: .purple) {
            if let server = NetworkDetail.dnsServers().first {
                GlassRow(icon: "server.rack", title: "当前 DNS 服务器",
                         value: server, tint: .purple)
                GlassDivider()
            }
            HStack(spacing: 8) {
                TextField("域名，如 www.baidu.com", text: $dnsHost)
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Button("DNS 查询") { tool.lookupDNS(dnsHost) }
                    .buttonStyle(.glass)
                    .disabled(tool.dnsLoading)
            }
            if !tool.dnsStatus.isEmpty {
                GlassRow(icon: "magnifyingglass", title: "DNS", value: tool.dnsStatus, tint: .purple)
            }
            ForEach(tool.dnsResults, id: \.self) { ip in
                GlassRow(icon: "network", title: "解析地址", value: ip, tint: .indigo)
            }
        }
    }
}

// MARK: - 流量统计（今日记录 + 本次开机累计）

enum TrafficStats {
    struct InterfaceTraffic: Equatable {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        static func + (lhs: InterfaceTraffic, rhs: InterfaceTraffic) -> InterfaceTraffic {
            InterfaceTraffic(received: lhs.received + rhs.received,
                             sent: lhs.sent + rhs.sent)
        }
    }

    struct Snapshot: Equatable {
        var wifi: InterfaceTraffic?
        var cellular: InterfaceTraffic?
        var total: InterfaceTraffic? {
            switch (wifi, cellular) {
            case let (w?, c?): return w + c
            case let (w?, nil): return w
            case let (nil, c?): return c
            case (nil, nil): return nil
            }
        }
    }

    /// 一次扫描全部接口，避免每个接口重复 getifaddrs。
    static func snapshot() -> Snapshot {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return Snapshot() }
        defer { freeifaddrs(ifaddr) }
        var wifi: InterfaceTraffic?
        var cellular: InterfaceTraffic?
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            defer { pointer = interface.ifa_next }
            guard let addr = interface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_LINK),
                  let data = interface.ifa_data else { continue }
            let name = String(cString: interface.ifa_name)
            let ifData = data.assumingMemoryBound(to: if_data.self).pointee
            let traffic = InterfaceTraffic(received: UInt64(ifData.ifi_ibytes),
                                           sent: UInt64(ifData.ifi_obytes))
            if name == "en0" {
                wifi = traffic
            } else if name.hasPrefix("pdp_ip") {
                cellular = (cellular ?? InterfaceTraffic()) + traffic
            }
        }
        return Snapshot(wifi: wifi, cellular: cellular)
    }

    static func format(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))))
    }
}

/// 今日流量：接口计数器只有开机累计，靠本 App 保存每日基线差分。
/// 首次打开当天只能从打开时起算，界面如实标注「今日记录」。
enum TrafficTodayStore {
    private static let lock = NSLock()
    private static var lastPersist = Date.distantPast

    struct Today: Equatable {
        var wifi = TrafficStats.InterfaceTraffic()
        var cellular = TrafficStats.InterfaceTraffic()
    }

    static func update(with snapshot: TrafficStats.Snapshot) -> Today {
        lock.lock()
        defer { lock.unlock() }
        let defaults = UserDefaults.standard
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let today = formatter.string(from: Date())
        let savedDay = defaults.string(forKey: "traffic.day")
        var state = load(defaults)
        if savedDay != today {
            // 新的一天：以上次见到的计数为基线（没有则以当前为基线）
            state.baselineWifi = state.lastWifi ?? snapshot.wifi
            state.baselineCell = state.lastCell ?? snapshot.cellular
            state.accumWifi = .init()
            state.accumCell = .init()
            defaults.set(today, forKey: "traffic.day")
        }
        let wifi = todayValue(current: snapshot.wifi,
                              baseline: &state.baselineWifi,
                              last: &state.lastWifi,
                              accumulated: &state.accumWifi)
        let cell = todayValue(current: snapshot.cellular,
                              baseline: &state.baselineCell,
                              last: &state.lastCell,
                              accumulated: &state.accumCell)
        if Date().timeIntervalSince(lastPersist) >= 15 {
            lastPersist = Date()
            save(state, defaults)
        }
        return Today(wifi: wifi, cellular: cell)
    }

    private struct State {
        var baselineWifi: TrafficStats.InterfaceTraffic?
        var baselineCell: TrafficStats.InterfaceTraffic?
        var lastWifi: TrafficStats.InterfaceTraffic?
        var lastCell: TrafficStats.InterfaceTraffic?
        var accumWifi = TrafficStats.InterfaceTraffic()
        var accumCell = TrafficStats.InterfaceTraffic()
    }

    private static func todayValue(
        current: TrafficStats.InterfaceTraffic?,
        baseline: inout TrafficStats.InterfaceTraffic?,
        last: inout TrafficStats.InterfaceTraffic?,
        accumulated: inout TrafficStats.InterfaceTraffic
    ) -> TrafficStats.InterfaceTraffic {
        guard let current else { return accumulated }
        if baseline == nil { baseline = current }
        if let last, current.received < last.received || current.sent < last.sent {
            // 重启后计数器清零：把重启后已用流量并入今日累计
            accumulated = accumulated + current
            baseline = current
        }
        last = current
        let base = baseline ?? current
        return TrafficStats.InterfaceTraffic(
            received: accumulated.received + (current.received >= base.received
                                              ? current.received - base.received : 0),
            sent: accumulated.sent + (current.sent >= base.sent
                                      ? current.sent - base.sent : 0))
    }

    private static func load(_ defaults: UserDefaults) -> State {
        func traffic(_ prefix: String) -> TrafficStats.InterfaceTraffic? {
            guard defaults.object(forKey: prefix + ".rx") != nil else { return nil }
            return .init(received: UInt64(defaults.integer(forKey: prefix + ".rx")),
                         sent: UInt64(defaults.integer(forKey: prefix + ".tx")))
        }
        return State(baselineWifi: traffic("traffic.baseWifi"),
                     baselineCell: traffic("traffic.baseCell"),
                     lastWifi: traffic("traffic.lastWifi"),
                     lastCell: traffic("traffic.lastCell"),
                     accumWifi: traffic("traffic.accumWifi") ?? .init(),
                     accumCell: traffic("traffic.accumCell") ?? .init())
    }

    private static func save(_ state: State, _ defaults: UserDefaults) {
        func store(_ traffic: TrafficStats.InterfaceTraffic?, _ prefix: String) {
            guard let traffic else { return }
            defaults.set(Int64(min(traffic.received, UInt64(Int64.max))),
                         forKey: prefix + ".rx")
            defaults.set(Int64(min(traffic.sent, UInt64(Int64.max))),
                         forKey: prefix + ".tx")
        }
        store(state.baselineWifi, "traffic.baseWifi")
        store(state.baselineCell, "traffic.baseCell")
        store(state.lastWifi, "traffic.lastWifi")
        store(state.lastCell, "traffic.lastCell")
        store(state.accumWifi, "traffic.accumWifi")
        store(state.accumCell, "traffic.accumCell")
    }
}

final class RealtimeTrafficManager: ObservableObject {
    @Published var downloadText: String?
    @Published var uploadText: String?
    @Published var snapshot = TrafficStats.Snapshot()
    @Published var today = TrafficTodayStore.Today()

    private var timer: Timer?
    private var previous: (traffic: TrafficStats.InterfaceTraffic, date: Date)?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previous = nil
    }

    func refreshOnce() { sample() }

    private func sample() {
        let current = TrafficStats.snapshot()
        if snapshot != current { snapshot = current }
        let todayValue = TrafficTodayStore.update(with: current)
        if today != todayValue { today = todayValue }
        guard let total = current.total else { return }
        let date = Date()
        if let previous {
            let seconds = date.timeIntervalSince(previous.date)
            if seconds > 0.2 {
                let down = total.received >= previous.traffic.received
                    ? Double(total.received - previous.traffic.received) / seconds : 0
                let up = total.sent >= previous.traffic.sent
                    ? Double(total.sent - previous.traffic.sent) / seconds : 0
                let downText = Self.speedText(down)
                let upText = Self.speedText(up)
                if downloadText != downText { downloadText = downText }
                if uploadText != upText { uploadText = upText }
            }
        }
        previous = (total, date)
    }

    private static func speedText(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= 1_000_000 {
            return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
        }
        if bytesPerSecond >= 1_000 {
            return String(format: "%.0f KB/s", bytesPerSecond / 1_000)
        }
        return String(format: "%.0f B/s", bytesPerSecond)
    }
}

struct TrafficSection: View {
    @StateObject private var realtime = RealtimeTrafficManager()

    var body: some View {
        GlassSection(title: "流量统计", icon: "arrow.up.arrow.down", tint: .indigo,
                     footer: "今日记录从本 App 当天首次打开起算（接口只有开机累计计数，重启会并入今日）；开机累计为本次开机以来流量。") {
            HStack(spacing: 10) {
                MetricTile(icon: "arrow.down.circle", label: "实时下载",
                           value: realtime.downloadText ?? "采样中…", tint: .green)
                MetricTile(icon: "arrow.up.circle", label: "实时上传",
                           value: realtime.uploadText ?? "采样中…", tint: .orange)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "wifi", label: "Wi-Fi 今日下载",
                           value: TrafficStats.format(realtime.today.wifi.received), tint: .teal)
                MetricTile(icon: "wifi", label: "Wi-Fi 今日上传",
                           value: TrafficStats.format(realtime.today.wifi.sent), tint: .blue)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "antenna.radiowaves.left.and.right", label: "蜂窝今日下载",
                           value: TrafficStats.format(realtime.today.cellular.received), tint: .indigo)
                MetricTile(icon: "antenna.radiowaves.left.and.right", label: "蜂窝今日上传",
                           value: TrafficStats.format(realtime.today.cellular.sent), tint: .purple)
            }
            if let wifi = realtime.snapshot.wifi {
                GlassRow(icon: "wifi", title: "Wi-Fi 开机累计",
                         value: "↓ \(TrafficStats.format(wifi.received)) · ↑ \(TrafficStats.format(wifi.sent))",
                         tint: .teal)
            }
            if let cell = realtime.snapshot.cellular {
                GlassRow(icon: "antenna.radiowaves.left.and.right", title: "蜂窝开机累计",
                         value: "↓ \(TrafficStats.format(cell.received)) · ↑ \(TrafficStats.format(cell.sent))",
                         tint: .indigo)
            }
            if realtime.snapshot.wifi == nil && realtime.snapshot.cellular == nil {
                GlassRow(icon: "arrow.up.arrow.down", title: "状态", value: "读不到流量数据", tint: .gray)
            }
            Button { realtime.refreshOnce() } label: {
                Label("刷新流量", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glass)
            .padding(.top, 4)
        }
        .onAppear { realtime.start() }
        .onDisappear { realtime.stop() }
    }
}
