import SwiftUI
import UIKit
import CoreTelephony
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

    struct InterfaceRow: Identifiable {
        let id = UUID()
        let name: String
        let address: String
        let netmask: String?
        let family: String
    }

    static func interfaces() -> [InterfaceRow] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var rows: [InterfaceRow] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let iface = current.pointee
            defer { pointer = iface.ifa_next }
            guard let addr = iface.ifa_addr else { continue }
            let family = addr.pointee.sa_family
            guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }
            let name = String(cString: iface.ifa_name)
            // 只看常用接口：WiFi en0、蜂窝 pdp_ip、VPN utun
            guard name == "en0" || name.hasPrefix("pdp_ip") || name.hasPrefix("utun") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                              &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            var address = String(cString: host)
            if let pct = address.firstIndex(of: "%") {
                address = String(address[..<pct])
            }
            if address.hasPrefix("fe80") { continue }
            var mask: String?
            if let netmask = iface.ifa_netmask {
                var mhost = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(netmask, socklen_t(netmask.pointee.sa_len),
                               &mhost, socklen_t(mhost.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    mask = String(cString: mhost)
                }
            }
            rows.append(InterfaceRow(name: interfaceLabel(name),
                                    address: address,
                                    netmask: mask,
                                    family: family == UInt8(AF_INET) ? "IPv4" : "IPv6"))
        }
        return rows
    }

    static func interfaceLabel(_ name: String) -> String {
        if name == "en0" { return "Wi-Fi (en0)" }
        if name.hasPrefix("pdp_ip") { return "蜂窝 (\(name))" }
        if name.hasPrefix("utun") { return "VPN (\(name))" }
        return name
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

final class WiFiDetailManager: ObservableObject {
    @Published var rows: [(String, String)] = []
    @Published var statusText = "未读取"
    @Published var loading = false

    func fetch() {
        guard !loading else { return }
        loading = true
        statusText = "读取中…"
        NEHotspotNetwork.fetchCurrent { [weak self] network in
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                guard let network else {
                    self.rows = []
                    self.statusText = "读不到（需定位权限且已连 Wi-Fi）"
                    return
                }
                var rows: [(String, String)] = []
                rows.append(("Wi-Fi 名称 (SSID)", network.ssid))
                rows.append(("路由器 MAC (BSSID)", network.bssid))
                rows.append(("信号强度", "\(Int((network.signalStrength * 100).rounded()))%"))
                rows.append(("加密方式", Self.securityName(network.securityType)))
                rows.append(("自动加入", network.didAutoJoin ? "是" : "否"))
                self.rows = rows
                self.statusText = "已读取"
            }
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

struct NetworkDetailSection: View {
    @StateObject private var wifi = WiFiDetailManager()
    @State private var refreshID = UUID()

    var body: some View {
        let sims = NetworkDetail.simDetails()
        let ifaces = NetworkDetail.interfaces()
        let dns = NetworkDetail.dnsServers()
        GlassSection(title: "网络详情", icon: "antenna.radiowaves.left.and.right", tint: .blue,
                     footer: "频段、RSRP、PCI、Wi-Fi 信道 iOS 不公开给普通 App，蜂窝详细拨 *3001#12345#* 用 Field Test 看。") {
            ForEach(Array(sims.enumerated()), id: \.element.id) { index, sim in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        IconTile(icon: "simcard", tint: .blue, size: 26)
                        Text("SIM 卡 \(index + 1)")
                            .font(.system(size: 16, weight: .semibold))
                        if sim.rows.contains(where: { $0.0 == "数据卡" }) {
                            StatusPill(text: "当前上网卡", icon: "checkmark", tint: .green)
                        }
                        Spacer(minLength: 0)
                    }
                    ForEach(sim.rows.filter { $0.0 != "数据卡" }, id: \.0) { row in
                        GlassRow(icon: "cellularbars", title: row.0, value: row.1, tint: .blue)
                    }
                }
                .padding(12)
                .background(DS.tileFill,
                            in: RoundedRectangle(cornerRadius: DS.tileRadius,
                                                 style: .continuous))
            }
            if !sims.isEmpty { GlassDivider() }
            if wifi.rows.isEmpty {
                GlassRow(icon: "wifi.slash", title: "Wi-Fi 详情", value: wifi.statusText, tint: .gray)
            } else {
                ForEach(wifi.rows, id: \.0) { row in
                    GlassRow(icon: "wifi", title: row.0, value: row.1, tint: .teal)
                }
            }
            Button { wifi.fetch() } label: {
                Label(wifi.loading ? "读取中…" : "读取 Wi-Fi 详情", systemImage: "wifi")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent).tint(.blue)
            .disabled(wifi.loading)
            .padding(.top, 4)
            if !ifaces.isEmpty {
                GlassDivider()
                ForEach(ifaces) { iface in
                    GlassRow(icon: "network", title: "\(iface.name) \(iface.family)",
                             value: iface.netmask.map { "\(iface.address) / \($0)" } ?? iface.address,
                             tint: .indigo)
                }
            }
            if !dns.isEmpty {
                GlassDivider()
                ForEach(dns, id: \.self) { server in
                    GlassRow(icon: "server.rack", title: "DNS 服务器", value: server, tint: .purple)
                }
            }
            Button {
                UIPasteboard.general.string = "*3001#12345#*"
                if let url = URL(string: "tel://") {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("复制 Field Test 代码并打开拨号", systemImage: "antenna.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent).tint(.orange)
            .padding(.top, 4)
            Button { refreshID = UUID() } label: {
                Label("刷新网络详情", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glass)
            .padding(.top, 4)
        }
        .id(refreshID)
    }
}
