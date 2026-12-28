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

// MARK: - DNS 查询与端口检测

final class DNSPortTool: ObservableObject {
    @Published var dnsResults: [String] = []
    @Published var dnsStatus = ""
    @Published var dnsLoading = false
    @Published var portStatus = ""
    @Published var portLoading = false

    func lookupDNS(_ host: String) {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !dnsLoading else { return }
        dnsLoading = true
        dnsStatus = "查询中…"
        dnsResults = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = Self.resolve(trimmed)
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

    func checkPort(host: String, portText: String) {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let portValue = UInt16(portText),
              let port = NWEndpoint.Port(rawValue: portValue), !portLoading else {
            portStatus = "请输入主机和有效端口（1-65535）"
            return
        }
        portLoading = true
        portStatus = "检测中…"
        let connection = NWConnection(host: NWEndpoint.Host(trimmed),
                                      port: port, using: .tcp)
        let queue = DispatchQueue(label: "deviceinfo.portcheck")
        let start = Date()
        var done = false
        let finish: (String) -> Void = { [weak self] text in
            DispatchQueue.main.async {
                guard !done else { return }
                done = true
                connection.cancel()
                self?.portLoading = false
                self?.portStatus = text
            }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let ms = Date().timeIntervalSince(start) * 1000
                finish(String(format: "%@:%d 开放（%.0f ms）", trimmed, portValue, ms))
            case .failed(let error):
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    finish("\(trimmed):\(portValue) 关闭（连接被拒绝）")
                } else {
                    finish("\(trimmed):\(portValue) 检测失败")
                }
            case .waiting(let error):
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    finish("\(trimmed):\(portValue) 关闭（连接被拒绝）")
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 5) {
            finish("\(trimmed):\(portValue) 超时（可能被防火墙拦截）")
        }
    }
}

struct DNSPortSection: View {
    @StateObject private var tool = DNSPortTool()
    @State private var dnsHost = ""
    @State private var portHost = ""
    @State private var portText = "443"

    var body: some View {
        GlassSection(title: "DNS 与端口", icon: "magnifyingglass", tint: .purple) {
            ForEach(NetworkDetail.dnsServers(), id: \.self) { server in
                GlassRow(icon: "server.rack", title: "当前 DNS 服务器",
                         value: server, tint: .purple)
            }
            if !NetworkDetail.dnsServers().isEmpty { GlassDivider() }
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
            GlassDivider()
            HStack(spacing: 8) {
                TextField("IP 或域名", text: $portHost)
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("端口", text: $portText)
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .keyboardType(.numberPad)
                    .frame(width: 76)
                Button("检测") { tool.checkPort(host: portHost, portText: portText) }
                    .buttonStyle(.glass)
                    .disabled(tool.portLoading)
            }
            if !tool.portStatus.isEmpty {
                GlassRow(icon: "door.left.hand.open", title: "端口", value: tool.portStatus, tint: .orange)
            }
        }
    }
}

// MARK: - 流量统计（本次开机）

enum TrafficStats {
    struct InterfaceTraffic {
        var received: UInt64 = 0
        var sent: UInt64 = 0
    }

    static func traffic(interface name: String) -> InterfaceTraffic? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if String(cString: interface.ifa_name) == name,
               let addr = interface.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = interface.ifa_data {
                let ifData = data.assumingMemoryBound(to: if_data.self).pointee
                return InterfaceTraffic(received: UInt64(ifData.ifi_ibytes),
                                        sent: UInt64(ifData.ifi_obytes))
            }
            pointer = interface.ifa_next
        }
        return nil
    }

    static func format(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

/// 实时上下行速度：每秒采样接口累计字节做差分（真读数，不估算）
final class RealtimeTrafficManager: ObservableObject {
    @Published var downloadText: String?
    @Published var uploadText: String?

    private var timer: Timer?
    private var previous: (received: UInt64, sent: UInt64, date: Date)?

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

    private func totals() -> (received: UInt64, sent: UInt64)? {
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var found = false
        for name in ["en0", "pdp_ip0", "pdp_ip1", "pdp_ip2", "pdp_ip3"] {
            if let traffic = TrafficStats.traffic(interface: name) {
                received += traffic.received
                sent += traffic.sent
                found = true
            }
        }
        return found ? (received, sent) : nil
    }

    private func sample() {
        guard let now = totals() else { return }
        let date = Date()
        if let previous {
            let seconds = date.timeIntervalSince(previous.date)
            if seconds > 0.2 {
                let down = now.received >= previous.received
                    ? Double(now.received - previous.received) / seconds : 0
                let up = now.sent >= previous.sent
                    ? Double(now.sent - previous.sent) / seconds : 0
                downloadText = Self.speedText(down)
                uploadText = Self.speedText(up)
            }
        }
        previous = (now.received, now.sent, date)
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
    @State private var refreshID = UUID()

    var body: some View {
        GlassSection(title: "流量统计", icon: "arrow.up.arrow.down", tint: .indigo,
                     footer: "实时速度每秒采样接口字节差分；累计为本次开机以来流量，重启清零。") {
            HStack(spacing: 10) {
                MetricTile(icon: "arrow.down.circle", label: "实时下载",
                           value: realtime.downloadText ?? "采样中…", tint: .green)
                MetricTile(icon: "arrow.up.circle", label: "实时上传",
                           value: realtime.uploadText ?? "采样中…", tint: .orange)
            }
            let wifi = TrafficStats.traffic(interface: "en0")
            let cell = Self.cellularTraffic()
            if let wifi {
                HStack(spacing: 10) {
                    MetricTile(icon: "arrow.down.circle", label: "WiFi 累计下载",
                               value: TrafficStats.format(wifi.received), tint: .teal)
                    MetricTile(icon: "arrow.up.circle", label: "WiFi 累计上传",
                               value: TrafficStats.format(wifi.sent), tint: .blue)
                }
            }
            if let cell {
                HStack(spacing: 10) {
                    MetricTile(icon: "arrow.down.circle", label: "蜂窝累计下载",
                               value: TrafficStats.format(cell.received), tint: .indigo)
                    MetricTile(icon: "arrow.up.circle", label: "蜂窝累计上传",
                               value: TrafficStats.format(cell.sent), tint: .purple)
                }
            }
            if wifi == nil && cell == nil {
                GlassRow(icon: "arrow.up.arrow.down", title: "状态", value: "读不到流量数据", tint: .gray)
            }
            Button { refreshID = UUID() } label: {
                Label("刷新累计流量", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glass)
            .padding(.top, 4)
        }
        .id(refreshID)
        .onAppear { realtime.start() }
        .onDisappear { realtime.stop() }
    }

    private static func cellularTraffic() -> TrafficStats.InterfaceTraffic? {
        var total: TrafficStats.InterfaceTraffic?
        for name in ["pdp_ip0", "pdp_ip1", "pdp_ip2", "pdp_ip3"] {
            if let traffic = TrafficStats.traffic(interface: name) {
                if total == nil { total = TrafficStats.InterfaceTraffic() }
                total?.received += traffic.received
                total?.sent += traffic.sent
            }
        }
        return total
    }
}
