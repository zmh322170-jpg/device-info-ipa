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
        // 中文接口优先：ip-api.com lang=zh-CN 直接返回中文国家/省/市
        // （免费版只有 http，Info.plist 已给 ip-api.com 加 ATS 例外）
        // 其余接口返回英文，靠下方映射表翻译成中文兜底
        let endpoints = [
            "http://ip-api.com/json/?lang=zh-CN&fields=status,country,countryCode,regionName,city,isp,org,query",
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
        request.setValue("DeviceInfo/1.9", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                // ip-api: query 是 IP、status=fail 为失败、regionName 是省
                // ipwho.is: country/region/city + connection.isp + country_code
                // ip.sb: country/region/city + isp/organization + country_code
                // ipapi.co: country_name/region/city + org + country_code
                guard error == nil, let data,
                      let json = try? JSONSerialization.jsonObject(with: data)
                        as? [String: Any],
                      let ip = (json["ip"] as? String) ?? (json["query"] as? String),
                      !ip.isEmpty,
                      (json["success"] as? Bool) != false,
                      (json["status"] as? String) != "fail" else {
                    self.tryEndpoint(endpoints, index: index + 1)
                    return
                }
                self.loading = false
                self.ip = ip
                let countryCode = ((json["countryCode"] as? String)
                    ?? (json["country_code"] as? String))?.uppercased()
                let country = (json["country"] as? String)
                    ?? (json["country_name"] as? String)
                let region = (json["regionName"] as? String)
                    ?? (json["region"] as? String)
                let city = json["city"] as? String
                // 归属地全中文：国家用 Locale 中文名，省/市查映射表
                var parts: [String] = []
                for part in [Self.chineseCountry(code: countryCode, fallback: country),
                             Self.chinesePlace(region),
                             Self.chinesePlace(city)] {
                    if let part, !part.isEmpty, !parts.contains(part) {
                        parts.append(part)
                    }
                }
                self.locationText = parts.isEmpty ? nil : parts.joined(separator: " · ")
                let connection = json["connection"] as? [String: Any]
                let rawOrg = (json["isp"] as? String)
                    ?? (connection?["isp"] as? String)
                    ?? (json["organization"] as? String)
                    ?? (json["org"] as? String)
                // 运营商：中国 IP 显示中文名，国外 IP 显示原名
                self.orgText = rawOrg.map {
                    countryCode == "CN" ? Self.chineseISP($0) : $0
                }
                self.statusText = "已获取"
            }
        }.resume()
    }

    // MARK: 中文翻译

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    private static func chineseCountry(code: String?, fallback: String?) -> String? {
        if let fallback, containsCJK(fallback) { return fallback }
        if let code, code.count == 2,
           let name = Locale(identifier: "zh-Hans")
               .localizedString(forRegionCode: code) {
            return name
        }
        return fallback
    }

    /// 省/市英文名 → 中文（中文接口已返回中文时原样保留；
    /// 映射表未收录的生僻地名保留原名，避免显示空白）
    private static func chinesePlace(_ raw: String?) -> String? {
        guard var name = raw?.trimmingCharacters(in: .whitespaces),
              !name.isEmpty else { return nil }
        if containsCJK(name) { return name }
        for suffix in [" Province", " Sheng", " Shi", " City",
                       " Autonomous Region", " Special Administrative Region"] {
            if name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
            }
        }
        return placeNames[name] ?? placeNames[name.lowercased()] ?? raw
    }

    private static func chineseISP(_ raw: String) -> String {
        if containsCJK(raw) { return raw }
        let lower = raw.lowercased()
        for (keys, chinese) in ispNames
        where keys.contains(where: { lower.contains($0) }) {
            return chinese
        }
        return raw
    }

    private static let ispNames: [([String], String)] = [
        (["chinanet", "china telecom", "china telecommunication"], "中国电信"),
        (["china unicom", "china netcom", "cncgroup", "cnc group"], "中国联通"),
        (["china mobile", "cmcc"], "中国移动"),
        (["china tietong", "tietong"], "中国铁通"),
        (["china broadnet", "broadnet", "cbn"], "中国广电"),
        (["cernet", "education and research"], "中国教育和科研计算机网"),
        (["cstnet", "science and technology network"], "中国科技网"),
        (["alibaba", "aliyun"], "阿里云"),
        (["tencent"], "腾讯云"),
        (["baidu"], "百度云"),
        (["huawei"], "华为云"),
        (["bytedance", "volcengine"], "火山引擎"),
        (["jd.com", "jingdong"], "京东云"),
        (["dr.peng", "dr peng", "peng博士"], "鹏博士"),
        (["great wall broadband", "gwbn"], "长城宽带"),
        (["wasu"], "华数传媒"),
        (["gehua"], "歌华有线"),
        (["china railcom", "railcom"], "中国铁通"),
    ]

    private static let placeNames: [String: String] = [
        // 中国省/直辖市/自治区
        "Beijing": "北京", "Tianjin": "天津", "Shanghai": "上海",
        "Chongqing": "重庆", "Hebei": "河北", "Shanxi": "山西",
        "Liaoning": "辽宁", "Jilin": "吉林", "Heilongjiang": "黑龙江",
        "Jiangsu": "江苏", "Zhejiang": "浙江", "Anhui": "安徽",
        "Fujian": "福建", "Jiangxi": "江西", "Shandong": "山东",
        "Henan": "河南", "Hubei": "湖北", "Hunan": "湖南",
        "Guangdong": "广东", "Hainan": "海南", "Sichuan": "四川",
        "Guizhou": "贵州", "Yunnan": "云南", "Shaanxi": "陕西",
        "Gansu": "甘肃", "Qinghai": "青海", "Taiwan": "台湾",
        "Inner Mongolia": "内蒙古", "Nei Mongol": "内蒙古",
        "Guangxi": "广西", "Tibet": "西藏", "Xizang": "西藏",
        "Ningxia": "宁夏", "Xinjiang": "新疆",
        "Hong Kong": "香港", "Macao": "澳门", "Macau": "澳门",
        // 中国常见城市
        "Guangzhou": "广州", "Shenzhen": "深圳", "Chengdu": "成都",
        "Hangzhou": "杭州", "Wuhan": "武汉", "Xi'an": "西安",
        "Xian": "西安", "Nanjing": "南京", "Suzhou": "苏州",
        "Dongguan": "东莞", "Foshan": "佛山", "Changsha": "长沙",
        "Zhengzhou": "郑州", "Qingdao": "青岛", "Dalian": "大连",
        "Xiamen": "厦门", "Kunming": "昆明", "Harbin": "哈尔滨",
        "Shenyang": "沈阳", "Jinan": "济南", "Hefei": "合肥",
        "Fuzhou": "福州", "Nanchang": "南昌", "Guiyang": "贵阳",
        "Nanning": "南宁", "Taiyuan": "太原", "Shijiazhuang": "石家庄",
        "Changchun": "长春", "Lanzhou": "兰州", "Urumqi": "乌鲁木齐",
        "Haikou": "海口", "Yinchuan": "银川", "Xining": "西宁",
        "Hohhot": "呼和浩特", "Lhasa": "拉萨", "Dazhou": "达州",
        "Mianyang": "绵阳", "Nanchong": "南充", "Leshan": "乐山",
        "Yibin": "宜宾", "Luzhou": "泸州", "Deyang": "德阳",
        "Zhuhai": "珠海", "Zhongshan": "中山", "Huizhou": "惠州",
        "Wuxi": "无锡", "Ningbo": "宁波", "Wenzhou": "温州",
        "Taipei": "台北", "Kaohsiung": "高雄", "Taichung": "台中",
        // 美国州/常见城市
        "California": "加利福尼亚州", "New York": "纽约州",
        "Texas": "得克萨斯州", "Florida": "佛罗里达州",
        "Washington": "华盛顿州", "Oregon": "俄勒冈州",
        "Nevada": "内华达州", "Arizona": "亚利桑那州",
        "Illinois": "伊利诺伊州", "Georgia": "佐治亚州",
        "Virginia": "弗吉尼亚州", "Colorado": "科罗拉多州",
        "Ohio": "俄亥俄州", "Pennsylvania": "宾夕法尼亚州",
        "Massachusetts": "马萨诸塞州", "Michigan": "密歇根州",
        "North Carolina": "北卡罗来纳州", "South Carolina": "南卡罗来纳州",
        "New Jersey": "新泽西州", "Utah": "犹他州",
        "Los Angeles": "洛杉矶", "San Francisco": "旧金山",
        "San Jose": "圣何塞", "Seattle": "西雅图", "Chicago": "芝加哥",
        "Houston": "休斯敦", "Dallas": "达拉斯", "Atlanta": "亚特兰大",
        "Boston": "波士顿", "Miami": "迈阿密", "Denver": "丹佛",
        "Phoenix": "菲尼克斯", "Las Vegas": "拉斯维加斯",
        "New York City": "纽约市", "Washington, D.C.": "华盛顿哥伦比亚特区",
        // 世界常见城市/地区
        "London": "伦敦", "Paris": "巴黎", "Berlin": "柏林",
        "Frankfurt": "法兰克福", "Munich": "慕尼黑",
        "Amsterdam": "阿姆斯特丹", "Tokyo": "东京", "Osaka": "大阪",
        "Seoul": "首尔", "Singapore": "新加坡", "Bangkok": "曼谷",
        "Jakarta": "雅加达", "Kuala Lumpur": "吉隆坡",
        "Manila": "马尼拉", "Hanoi": "河内", "Ho Chi Minh City": "胡志明市",
        "Mumbai": "孟买", "Delhi": "德里", "New Delhi": "新德里",
        "Sydney": "悉尼", "Melbourne": "墨尔本", "Toronto": "多伦多",
        "Vancouver": "温哥华", "Moscow": "莫斯科", "Dubai": "迪拜",
        "Istanbul": "伊斯坦布尔", "Madrid": "马德里", "Rome": "罗马",
        "Milan": "米兰", "Zurich": "苏黎世", "Vienna": "维也纳",
        "Stockholm": "斯德哥尔摩", "Warsaw": "华沙", "Prague": "布拉格",
        "England": "英格兰", "Scotland": "苏格兰", "Wales": "威尔士",
        "Ontario": "安大略省", "Quebec": "魁北克省",
        "British Columbia": "不列颠哥伦比亚省",
        "New South Wales": "新南威尔士州", "Victoria": "维多利亚州",
        "Bavaria": "巴伐利亚州", "Hesse": "黑森州",
        "Île-de-France": "法兰西岛大区", "Kanto": "关东地方",
        "Kansai": "关西地方", "Maharashtra": "马哈拉施特拉邦",
    ]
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
    @StateObject private var network = NetworkMonitor()
    @StateObject private var publicIP = PublicIPManager()
    @StateObject private var scanner = LANScanner()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    connectionHero
                    connectionSection
                    NetworkDetailSection()
                    WiFiSignalSection()
                    publicIPSection
                    SpeedTestSection()
                    DNSPortSection()
                    TrafficSection()
                    lanSection
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
            }
            .glassPageBackground()
            .navigationTitle("网络")
        }
        .onDisappear { scanner.stop() }
    }

    private var connectionHero: some View {
        HStack(spacing: 16) {
            IconTile(icon: network.connectionText == "Wi-Fi" ? "wifi"
                         : (network.connectionText == "无网络" ? "wifi.slash"
                            : "antenna.radiowaves.left.and.right"),
                     tint: network.connectionText == "无网络" ? .red : .blue,
                     size: 52)
            VStack(alignment: .leading, spacing: 6) {
                Text(network.connectionText)
                    .font(.system(size: 24, weight: .bold))
                HStack(spacing: 6) {
                    if DeviceInfo.radioTechText != "未知" {
                        StatusPill(text: DeviceInfo.radioTechText,
                                   icon: "cellularbars", tint: .blue)
                    }
                    if network.isExpensive {
                        StatusPill(text: "计费网络",
                                   icon: "exclamationmark.triangle", tint: .orange)
                    }
                    if network.isConstrained {
                        StatusPill(text: "低数据模式", icon: "tortoise", tint: .gray)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .glassCard()
    }

    private var connectionSection: some View {
        GlassSection(title: "连接", icon: "wifi", tint: .blue) {
            GlassRow(icon: "wifi", title: "连接类型", value: network.connectionText, tint: .blue)
            if let wifiIP = DeviceInfo.ipAddress(interface: "en0") {
                GlassDivider()
                GlassRow(icon: "network", title: "Wi-Fi IP", value: wifiIP, tint: .teal)
            }
            if let cellIP = DeviceInfo.ipAddress(interface: "pdp_ip0") {
                GlassDivider()
                GlassRow(icon: "antenna.radiowaves.left.and.right", title: "蜂窝 IP", value: cellIP, tint: .indigo)
            }
            if DeviceInfo.radioTechText != "未知" {
                GlassDivider()
                GlassRow(icon: "cellularbars", title: "蜂窝网络", value: DeviceInfo.radioTechText, tint: .blue)
            }
            if network.isExpensive {
                GlassDivider()
                GlassRow(icon: "exclamationmark.triangle", title: "计费网络", value: "是（流量可能计费）", tint: .orange)
            }
            if network.isConstrained {
                GlassDivider()
                GlassRow(icon: "tortoise", title: "低数据模式", value: "已开启", tint: .gray)
            }
        }
    }

    private var publicIPSection: some View {
        GlassSection(title: "公网 IP", icon: "globe", tint: .indigo,
                     footer: "通过公开 IP 接口查询（多接口自动切换），归属地为 IP 数据库结果，可能与实际位置有偏差。") {
            if let ip = publicIP.ip {
                Text(ip)
                    .dsNumber(size: 26, weight: .bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)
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
                    .padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            .tint(.blue)
            .disabled(publicIP.loading)
            .padding(.top, 4)
        }
    }

    private var lanSection: some View {
        GlassSection(title: "局域网扫描", icon: "radar", tint: .teal,
                     footer: "扫描同网段 1-254 地址的常用端口。首次扫描需允许「本地网络」权限。只开特定端口或防火墙严格的设备可能扫不到，结果不含本机。") {
            if let wifiIP = DeviceInfo.ipAddress(interface: "en0") {
                GlassRow(icon: "wifi", title: "本机 Wi-Fi IP", value: wifiIP, tint: .blue)
                GlassDivider()
            }
            GlassRow(icon: "antenna.radiowaves.left.and.right", title: "状态", value: scanner.statusText, tint: .teal)
            if scanner.scanning {
                BarGauge(label: "扫描进度",
                         valueText: "\(Int(scanner.progress * 100))%",
                         fraction: scanner.progress, tint: .blue)
                Button(role: .destructive) { scanner.stop() } label: {
                    Label("停止扫描", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glass)
                .tint(.red)
            } else {
                Button { scanner.start() } label: {
                    Label("扫描局域网设备", systemImage: "radar")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent)
                .tint(.blue)
            }
            ForEach(scanner.devices, id: \.self) { ip in
                GlassDivider()
                GlassRow(icon: "desktopcomputer", title: ip, value: "在线", tint: .green)
            }
        }
    }
}
