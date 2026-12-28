import SwiftUI
import UIKit
import CoreTelephony
import CoreLocation
import Network
import NetworkExtension
import Darwin

// MARK: - 网络详情（系统公开接口能读到的全部）
// 说明：RSRP/PCI/频段/WiFi信道 iOS 不公开给普通 App，
// 蜂窝详细请用 Field Test（拨 *3001#12345#*）。

struct SIMDetail: Identifiable {
    let id: String
    var rows: [(String, String)] = []
}

enum NetworkDetail {
    static func simDetails() -> [SIMDetail] {
        let info = CTTelephonyNetworkInfo()
        guard let providers = info.serviceSubscriberCellularProviders else { return [] }
        let techs = info.serviceCurrentRadioAccessTechnology ?? [:]
        var result: [SIMDetail] = []
        for (key, carrier) in providers.sorted(by: { $0.key < $1.key }) {
            var rows: [(String, String)] = []
            if let name = carrier.carrierName, !name.isEmpty, name != "--" {
                rows.append(("运营商", name))
            }
            if let tech = techs[key] {
                rows.append(("当前制式", radioName(tech)))
            }
            if let mcc = carrier.mobileCountryCode, let mnc = carrier.mobileNetworkCode,
               mcc != "65535", mnc != "65535" {
                rows.append(("PLMN (MCC-MNC)", "\(mcc)-\(mnc)"))
            }
            if let iso = carrier.isoCountryCode, !iso.isEmpty, iso != "--" {
                rows.append(("国家代码", iso.uppercased()))
            }
            rows.append(("VoIP", carrier.allowsVOIP ? "支持" : "不支持"))
            if info.dataServiceIdentifier == key {
                rows.append(("数据卡", "是（当前上网卡）"))
            }
            if !rows.isEmpty {
                result.append(SIMDetail(id: key, rows: rows))
            }
        }
        return result
    }

    static func radioName(_ tech: String) -> String {
        switch tech {
        case CTRadioAccessTechnologyNR: return "5G NR (SA)"
        case CTRadioAccessTechnologyNRNSA: return "5G NR (NSA)"
        case CTRadioAccessTechnologyLTE: return "4G LTE"
        case CTRadioAccessTechnologyWCDMA: return "3G WCDMA"
        case CTRadioAccessTechnologyHSDPA: return "3G HSDPA"
        case CTRadioAccessTechnologyHSUPA: return "3G HSUPA"
        case CTRadioAccessTechnologyGPRS: return "2G GPRS"
        case CTRadioAccessTechnologyEdge: return "2G EDGE"
        default: return tech
        }
    }

    /// 只留 IPv4 简洁显示：Wi-Fi / 蜂窝 / VPN 各一条（同类多条去重）
    static func ipv4Addresses() -> [(label: String, address: String)] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var rows: [(label: String, address: String)] = []
        var seenLabels = Set<String>()
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let iface = current.pointee
            defer { pointer = iface.ifa_next }
            guard let addr = iface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: iface.ifa_name)
            let label: String
            if name == "en0" {
                label = "Wi-Fi IP"
            } else if name.hasPrefix("pdp_ip") {
                label = "蜂窝 IP"
            } else if name.hasPrefix("utun") {
                label = "VPN IP"
            } else {
                continue
            }
            guard !seenLabels.contains(label) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                              &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            seenLabels.insert(label)
            rows.append((label, String(cString: host)))
        }
        // 固定顺序：Wi-Fi → 蜂窝 → VPN
        let order = ["Wi-Fi IP", "蜂窝 IP", "VPN IP"]
        return rows.sorted {
            (order.firstIndex(of: $0.label) ?? 99)
                < (order.firstIndex(of: $1.label) ?? 99)
        }
    }

    static func dnsServers() -> [String] {
        guard let text = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8) else {
            return []
        }
        var servers: [String] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count >= 2, parts[0] == "nameserver" {
                let server = String(parts[1])
                if !servers.contains(server) { servers.append(server) }
            }
        }
        return servers
    }
}

// MARK: - Wi-Fi 详情（先请求定位授权，再读 NEHotspotNetwork）
//
// 旧 bug：直接调 NEHotspotNetwork.fetchCurrent，从没请求过定位授权，
// 系统不弹框、直接返回 nil，看起来像按钮没反应。
// 现在：未决定 → 请求授权（弹系统框），授权后自动读取；
// 已拒绝 → 按钮跳系统设置。

final class WiFiDetailManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var rows: [(String, String)] = []
    @Published var signalStrength: Double?
    @Published var statusText = "未读取"
    @Published var loading = false
    @Published var authorizationStatus: CLAuthorizationStatus

    private let locationManager = CLLocationManager()
    private var pendingFetch = false

    override init() {
        authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func fetch() {
        guard !loading else { return }
        authorizationStatus = locationManager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            pendingFetch = true
            statusText = "等待定位授权…"
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            readCurrentNetwork()
        case .denied, .restricted:
            statusText = "定位权限已拒绝，去设置里打开后才能读 Wi-Fi 名称"
        @unknown default:
            statusText = "定位权限状态未知"
        }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func readCurrentNetwork() {
        loading = true
        statusText = "读取中…"
        NEHotspotNetwork.fetchCurrent { [weak self] network in
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                guard let network else {
                    self.rows = []
                    self.signalStrength = nil
                    self.statusText = "读不到（请确认已连接 Wi-Fi）"
                    return
                }
                var rows: [(String, String)] = []
                rows.append(("Wi-Fi 名称 (SSID)", network.ssid))
                rows.append(("路由器 MAC (BSSID)", network.bssid))
                rows.append(("加密方式", Self.securityName(network.securityType)))
                rows.append(("自动加入", network.didAutoJoin ? "是" : "否"))
                self.rows = rows
                self.signalStrength = network.signalStrength
                self.statusText = "已读取"
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if pendingFetch {
                pendingFetch = false
                readCurrentNetwork()
            }
        case .denied, .restricted:
            pendingFetch = false
            statusText = "定位权限已拒绝，去设置里打开后才能读 Wi-Fi 名称"
        default:
            break
        }
    }

    static func securityName(_ type: NEHotspotNetworkSecurityType) -> String {
        switch type {
        case .open: return "开放（无加密）"
        case .WEP: return "WEP"
        case .personal: return "WPA/WPA2 个人"
        case .enterprise: return "WPA 企业"
        case .unknown: return "未知"
        @unknown default: return "未知"
        }
    }
}

// MARK: - 网关延迟（TCP 连网关计时，连上或被拒绝都算有回应）

final class GatewayLatencyManager: ObservableObject {
    @Published var latencyText: String?
    @Published var measuring = false

    func measure(gateway: String) {
        guard !measuring else { return }
        measuring = true
        latencyText = "测量中…"
        probe(host: gateway, ports: [80, 443, 53], index: 0) { [weak self] ms in
            DispatchQueue.main.async {
                guard let self else { return }
                self.measuring = false
                self.latencyText = ms.map { String(format: "%.0f ms", $0) }
                    ?? "无回应"
            }
        }
    }

    private func probe(host: String, ports: [UInt16], index: Int,
                       completion: @escaping (Double?) -> Void) {
        guard index < ports.count, let port = NWEndpoint.Port(rawValue: ports[index]) else {
            completion(nil)
            return
        }
        let connection = NWConnection(host: NWEndpoint.Host(host),
                                      port: port, using: .tcp)
        let queue = DispatchQueue(label: "deviceinfo.gateway")
        let start = Date()
        var done = false
        let finish: (Bool) -> Void = { [weak self] responded in
            queue.async {
                guard !done else { return }
                done = true
                connection.cancel()
                if responded {
                    completion(Date().timeIntervalSince(start) * 1000)
                } else {
                    self?.probe(host: host, ports: ports,
                                index: index + 1, completion: completion)
                }
            }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(true)
            case .failed(let error), .waiting(let error):
                if case .posix(let code) = error, code == .ECONNREFUSED {
                    finish(true)
                } else if case .failed = state {
                    finish(false)
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 1.5) { finish(false) }
    }
}

// MARK: - Wi-Fi 分区

struct WiFiDetailSection: View {
    @ObservedObject var network: NetworkMonitor
    @StateObject private var wifi = WiFiDetailManager()
    @StateObject private var gatewayLatency = GatewayLatencyManager()

    var body: some View {
        let wifiIP = NetworkDetail.ipv4Addresses()
            .first { $0.label == "Wi-Fi IP" }?.address
        GlassSection(title: "Wi-Fi", icon: "wifi", tint: .teal,
                     footer: "Wi-Fi 名称需定位权限，点读取时会弹系统授权框；信号强度为系统给的相对值，信道 iOS 不公开。") {
            if wifi.rows.isEmpty {
                GlassRow(icon: "wifi.slash", title: "Wi-Fi 详情",
                         value: wifi.statusText, tint: .gray)
            } else {
                ForEach(Array(wifi.rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { GlassDivider() }
                    GlassRow(icon: "wifi", title: row.0, value: row.1, tint: .teal)
                }
                if let signal = wifi.signalStrength {
                    GlassDivider()
                    BarGauge(label: "Wi-Fi 信号",
                             valueText: "\(Int((signal * 100).rounded()))% · \(signalLevel(signal))",
                             fraction: signal,
                             tint: signal < 0.3 ? .red
                                 : (signal < 0.6 ? .orange : .green))
                }
            }
            if let wifiIP {
                GlassDivider()
                GlassRow(icon: "network", title: "Wi-Fi IP",
                         value: wifiIP, tint: .blue)
            }
            if let gateway = network.gatewayText {
                GlassDivider()
                GlassRow(icon: "router", title: "网关",
                         value: gateway, tint: .indigo)
                if let latency = gatewayLatency.latencyText {
                    GlassDivider()
                    GlassRow(icon: "timer", title: "网关延迟",
                             value: latency, tint: .green)
                }
            }
            if wifi.isDenied {
                Button { wifi.openSettings() } label: {
                    Label("去设置打开定位权限", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.orange)
                .padding(.top, 4)
            } else {
                Button { wifi.fetch() } label: {
                    Label(wifi.loading ? "读取中…" : "读取 Wi-Fi 详情",
                          systemImage: "wifi")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue)
                .disabled(wifi.loading)
                .padding(.top, 4)
            }
            if let gateway = network.gatewayText {
                Button { gatewayLatency.measure(gateway: gateway) } label: {
                    Label(gatewayLatency.measuring ? "测量中…" : "测网关延迟",
                          systemImage: "timer")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glass)
                .disabled(gatewayLatency.measuring)
                .padding(.top, 4)
            }
        }
    }

    private func signalLevel(_ signal: Double) -> String {
        switch signal {
        case ..<0.3: return "弱"
        case ..<0.6: return "中"
        case ..<0.85: return "强"
        default: return "极强"
        }
    }
}

// MARK: - 双卡分区（含 Field Test 入口）

struct SIMDetailSection: View {
    @State private var copiedFieldTest = false

    var body: some View {
        let sims = NetworkDetail.simDetails()
        let cellIP = NetworkDetail.ipv4Addresses()
            .first { $0.label == "蜂窝 IP" }?.address
        GlassSection(title: "双卡信息", icon: "simcard", tint: .blue,
                     footer: "频段、RSRP、PCI iOS 不公开给普通 App，蜂窝详细用 Field Test 看：点下面按钮复制代码，去拨号盘长按粘贴后拨打。") {
            if sims.isEmpty {
                GlassRow(icon: "simcard", title: "SIM 卡",
                         value: "读不到 SIM 信息", tint: .gray)
            }
            ForEach(Array(sims.enumerated()), id: \.element.id) { index, sim in
                if index > 0 { GlassDivider() }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        IconTile(icon: "simcard", tint: .blue, size: 26)
                        Text("SIM 卡 \(index + 1)")
                            .font(.system(size: 16, weight: .semibold))
                        if sim.rows.contains(where: { $0.0 == "数据卡" }) {
                            StatusPill(text: "当前上网卡",
                                       icon: "checkmark", tint: .green)
                        }
                        Spacer(minLength: 0)
                    }
                    ForEach(sim.rows.filter { $0.0 != "数据卡" }, id: \.0) { row in
                        GlassRow(icon: "cellularbars", title: row.0,
                                 value: row.1, tint: .blue)
                    }
                }
                .padding(12)
                .background(DS.tileFill,
                            in: RoundedRectangle(cornerRadius: DS.tileRadius,
                                                 style: .continuous))
            }
            if let cellIP {
                GlassDivider()
                GlassRow(icon: "antenna.radiowaves.left.and.right",
                         title: "蜂窝 IP", value: cellIP, tint: .indigo)
            }
            Button {
                UIPasteboard.general.string = "*3001#12345#*"
                copiedFieldTest = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    copiedFieldTest = false
                }
            } label: {
                Label(copiedFieldTest
                      ? "已复制，去拨号盘长按粘贴拨打"
                      : "复制 Field Test 代码",
                      systemImage: copiedFieldTest
                      ? "checkmark.circle.fill"
                      : "antenna.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            .tint(copiedFieldTest ? .green : .orange)
            .padding(.top, 4)
        }
    }
}
