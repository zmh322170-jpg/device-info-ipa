import SwiftUI
import Network
import Darwin

// MARK: - 公网 IP 与归属地

final class PublicIPManager: ObservableObject {
    @Published var ip: String?
    @Published var locationText: String?
    @Published var orgText: String?
    @Published var statusText = "未获取"
    @Published var loading = false

    func fetch() {
        guard !loading else { return }
        loading = true
        statusText = "获取中…"
        // 多接口依次尝试（ipapi.co 国内常被墙，放最后兜底）
        let endpoints = [
            "https://ipwho.is/",
            "https://api.ip.sb/geoip",
            "https://ipapi.co/json/",
            "https://api.ipify.org?format=json",
        ]
        tryEndpoint(endpoints, index: 0)
    }

    private func tryEndpoint(_ endpoints: [String], index: Int) {
        guard index < endpoints.count, let url = URL(string: endpoints[index]) else {
            loading = false
            statusText = "获取失败，可重试"
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("DeviceInfo/1.5", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil, let data,
                      let json = try? JSONSerialization.jsonObject(with: data)
                        as? [String: Any],
                      let ip = json["ip"] as? String, !ip.isEmpty,
                      (json["success"] as? Bool) != false else {
                    self.tryEndpoint(endpoints, index: index + 1)
                    return
                }
                self.loading = false
                self.ip = ip
                // ipwho.is: country/region/city + connection.isp
                // ip.sb: country/region/city + isp/organization
                // ipapi.co: country_name/region/city + org
                let country = (json["country"] as? String)
                    ?? (json["country_name"] as? String)
                let parts = [country, json["region"] as? String,
                             json["city"] as? String]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                self.locationText = parts.isEmpty ? nil : parts.joined(separator: " · ")
                let connection = json["connection"] as? [String: Any]
                self.orgText = (connection?["isp"] as? String)
                    ?? (json["isp"] as? String)
                    ?? (json["organization"] as? String)
                    ?? (json["org"] as? String)
                self.statusText = "已获取"
            }
        }.resume()
    }

}

// MARK: - 局域网扫描

final class LANScanner: ObservableObject {
    @Published var devices: [String] = []
    @Published var scanning = false
    @Published var progress: Double = 0
    @Published var statusText = "未扫描"

    private let lock = NSLock()
    private var cancelled = false
    private var finishedCount = 0

    func start() {
        guard !scanning else { return }
        guard let wifiIP = DeviceInfo.ipAddress(interface: "en0") else {
            statusText = "未连接 Wi-Fi，无法扫描"
            return
        }
        let parts = wifiIP.split(separator: ".")
        guard parts.count == 4 else {
            statusText = "本机 IP 异常，无法扫描"
            return
        }
        let prefix = parts[0...2].joined(separator: ".")
        devices = []
        progress = 0
        finishedCount = 0
        lock.lock()
        cancelled = false
        lock.unlock()
        scanning = true
        statusText = "扫描 \(prefix).1-254 中…"

        // 并发上限 32，避免连接数爆炸
        let semaphore = DispatchSemaphore(value: 32)
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "deviceinfo.lanscan",
                                  attributes: .concurrent)

        for host in 1...254 {
            let ip = "\(prefix).\(host)"
            if ip == wifiIP {
                noteFinished(total: 254)
                continue
            }
            group.enter()
            queue.async { [weak self] in
                semaphore.wait()
                defer {
                    semaphore.signal()
                    group.leave()
                }
                guard let self, !self.isCancelled else {
                    self?.noteFinished(total: 254)
                    return
                }
                self.probe(ip: ip) { alive in
                    if alive {
                        DispatchQueue.main.async {
                            if !self.devices.contains(ip) {
                                self.devices.append(ip)
                                self.devices.sort {
                                    (Int($0.split(separator: ".").last ?? "0") ?? 0)
                                        < (Int($1.split(separator: ".").last ?? "0") ?? 0)
                                }
                            }
                        }
                    }
                    self.noteFinished(total: 254)
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.scanning = false
            self.progress = 1
            self.statusText = self.isCancelled
                ? "已停止，发现 \(self.devices.count) 台"
                : "扫描完成，发现 \(self.devices.count) 台（不含本机）"
        }
    }

    func stop() {
        lock.lock()
        cancelled = true
        lock.unlock()
        statusText = "正在停止…"
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func noteFinished(total: Int) {
        lock.lock()
        finishedCount += 1
        let done = finishedCount
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.progress = Double(done) / Double(total)
        }
    }

    /// 依次试常用端口：连上或被拒绝（RST）都说明主机在线；全部超时算不在线
    private func probe(ip: String, completion: @escaping (Bool) -> Void) {
        probePort(ip: ip, ports: [80, 443, 22, 53], index: 0, completion: completion)
    }

    private func probePort(ip: String, ports: [UInt16], index: Int,
                           completion: @escaping (Bool) -> Void) {
        if isCancelled || index >= ports.count {
            completion(false)
            return
        }
        guard let port = NWEndpoint.Port(rawValue: ports[index]) else {
            completion(false)
            return
        }
        let connection = NWConnection(host: NWEndpoint.Host(ip),
                                      port: port, using: .tcp)
        let queue = DispatchQueue(label: "deviceinfo.probe")
        var done = false
        let finish: (Bool) -> Void = { [weak self] alive in
            queue.async {
                guard !done else { return }
                done = true
                connection.cancel()
                if alive {
                    completion(true)
                } else {
                    self?.probePort(ip: ip, ports: ports,
                                    index: index + 1, completion: completion)
                }
            }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(true)
            case .failed(let error):
                // 连接被拒绝说明主机在线只是端口没开
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    finish(true)
                } else {
                    finish(false)
                }
            case .waiting(let error):
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    finish(true)
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 0.45) {
            finish(false)
        }
    }
}

// MARK: - 网络页签

struct NetworkView: View {
    @StateObject private var publicIP = PublicIPManager()
    @StateObject private var scanner = LANScanner()

    var body: some View {
        NavigationStack {
            ScrollView {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        publicIPSection
                        lanSection
                    }
                    .padding(16)
                }
            }
            .glassPageBackground()
            .navigationTitle("网络")
        }
        .onDisappear { scanner.stop() }
    }

    private var publicIPSection: some View {
        GlassSection(title: "公网 IP", icon: "globe",
                     footer: "通过公开 IP 接口查询（多接口自动切换），归属地为 IP 数据库结果，可能与实际位置有偏差。") {
            if let ip = publicIP.ip {
                GlassRow(icon: "globe", title: "公网 IP", value: ip, tint: .indigo)
                if let location = publicIP.locationText {
                    GlassDivider()
                    GlassRow(icon: "mappin.and.ellipse", title: "归属地", value: location, tint: .pink)
                }
                if let org = publicIP.orgText {
                    GlassDivider()
                    GlassRow(icon: "building.2", title: "运营商", value: org, tint: .purple)
                }
            } else {
                GlassRow(icon: "globe", title: "状态", value: publicIP.statusText, tint: .indigo)
            }
            Button { publicIP.fetch() } label: {
                Label(publicIP.loading ? "获取中…" : "获取公网 IP", systemImage: "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.teal)
            .disabled(publicIP.loading)
            .padding(.top, 4)
        }
    }

    private var lanSection: some View {
        GlassSection(title: "局域网扫描", icon: "radar",
                     footer: "扫描同网段 1-254 地址的常用端口。首次扫描需允许「本地网络」权限。只开特定端口或防火墙严格的设备可能扫不到，结果不含本机。") {
            if let wifiIP = DeviceInfo.ipAddress(interface: "en0") {
                GlassRow(icon: "wifi", title: "本机 Wi-Fi IP", value: wifiIP, tint: .blue)
                GlassDivider()
            }
            GlassRow(icon: "antenna.radiowaves.left.and.right", title: "状态", value: scanner.statusText, tint: .teal)
            if scanner.scanning {
                ProgressView(value: scanner.progress) {
                    Text("扫描进度 \(Int(scanner.progress * 100))%")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .tint(.teal)
                Button(role: .destructive) { scanner.stop() } label: {
                    Label("停止扫描", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(.red)
            } else {
                Button { scanner.start() } label: {
                    Label("扫描局域网设备", systemImage: "radar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.indigo)
            }
            ForEach(scanner.devices, id: \.self) { ip in
                GlassDivider()
                GlassRow(icon: "desktopcomputer", title: ip, value: "在线", tint: .green)
            }
        }
    }
}
