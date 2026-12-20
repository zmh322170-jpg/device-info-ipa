import SwiftUI
import CoreLocation
import AVFoundation
import CoreMedia
import Darwin

// MARK: - GPS

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    @Published var heading: Double?
    @Published var statusText = "未开启"
    @Published var running = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            statusText = "等待授权…"
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            begin()
        case .denied, .restricted:
            statusText = "定位权限被拒绝，请到设置里开启"
        @unknown default:
            statusText = "未知状态"
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        running = false
        statusText = "已停止"
    }

    private func begin() {
        running = true
        statusText = "定位中…"
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways {
            begin()
        } else if manager.authorizationStatus == .denied
            || manager.authorizationStatus == .restricted {
            statusText = "定位权限被拒绝，请到设置里开启"
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        location = latest
        statusText = "已定位"
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateHeading newHeading: CLHeading) {
        if newHeading.trueHeading >= 0 {
            heading = newHeading.trueHeading
        } else if newHeading.magneticHeading >= 0 {
            heading = newHeading.magneticHeading
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        statusText = "定位失败：\(error.localizedDescription)"
    }
}

struct GPSSection: View {
    @StateObject private var gps = LocationManager()

    var body: some View {
        Section {
            if let loc = gps.location {
                row("location", "纬度", String(format: "%.6f", loc.coordinate.latitude))
                row("location", "经度", String(format: "%.6f", loc.coordinate.longitude))
                row("mountain.2", "海拔", String(format: "%.1f 米", loc.altitude))
                row("speedometer", "速度", speedText(loc.speed))
                row("scope", "水平精度", loc.horizontalAccuracy >= 0
                    ? String(format: "±%.1f 米", loc.horizontalAccuracy) : "未知")
                row("safari", "航向", headingText)
            } else {
                row("location.slash", "状态", gps.statusText)
            }
            if gps.running {
                Button(role: .destructive) {
                    gps.stop()
                } label: {
                    Label("停止定位", systemImage: "stop.circle")
                }
            } else {
                Button {
                    gps.start()
                } label: {
                    Label("开始定位", systemImage: "location.fill")
                }
            }
        } header: {
            Text("GPS")
        } footer: {
            Text("点击开始后才会请求定位权限。室内信号弱时精度较差。")
        }
        .onDisappear { gps.stop() }
    }

    private func speedText(_ speed: CLLocationSpeed) -> String {
        guard speed >= 0 else { return "未知" }
        return String(format: "%.1f 米/秒（%.1f 公里/时）", speed, speed * 3.6)
    }

    private var headingText: String {
        guard let heading = gps.heading else { return "未知" }
        let directions = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
        let index = Int((heading + 22.5) / 45.0) % 8
        return String(format: "%.0f° %@", heading, directions[index])
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - 环境光估算（摄像头曝光参数）

final class AmbientLightManager: NSObject, ObservableObject,
    AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var luxEstimate: Double?
    @Published var iso: Float?
    @Published var exposureMs: Double?
    @Published var statusText = "未开启"
    @Published var running = false

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "deviceinfo.camera")
    private var device: AVCaptureDevice?
    private var timer: Timer?

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            begin()
        case .notDetermined:
            statusText = "等待授权…"
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.begin()
                    } else {
                        self?.statusText = "摄像头权限被拒绝，请到设置里开启"
                    }
                }
            }
        default:
            statusText = "摄像头权限被拒绝，请到设置里开启"
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        running = false
        statusText = "已停止"
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    private func begin() {
        guard !running else { return }
        running = true
        statusText = "读取中…"
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.inputs.isEmpty {
                guard let camera = AVCaptureDevice.default(
                        .builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: camera),
                      self.session.canAddInput(input) else {
                    DispatchQueue.main.async {
                        self.statusText = "摄像头不可用"
                        self.running = false
                    }
                    return
                }
                self.device = camera
                self.session.beginConfiguration()
                self.session.addInput(input)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.sessionQueue)
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                }
                self.session.commitConfiguration()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async { self.startPolling() }
        }
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.poll()
        }
        poll()
    }

    private func poll() {
        guard let device else { return }
        let isoValue = device.iso
        let seconds = CMTimeGetSeconds(device.exposureDuration)
        guard isoValue > 0, seconds > 0 else { return }
        iso = isoValue
        exposureMs = seconds * 1000
        // EV100 = log2(N²/t) - log2(ISO/100)；照度 ≈ 2.5 × 2^EV100（粗略估算）
        let aperture = Double(device.lensAperture)
        let ev = log2(aperture * aperture / seconds) - log2(Double(isoValue) / 100.0)
        luxEstimate = 2.5 * pow(2.0, ev)
        statusText = "估算中"
    }

    var levelText: String {
        guard let lux = luxEstimate else { return "未知" }
        switch lux {
        case ..<10: return "很暗"
        case ..<100: return "昏暗"
        case ..<500: return "室内"
        case ..<5000: return "明亮"
        default: return "强光"
        }
    }
}

struct AmbientLightSection: View {
    @StateObject private var light = AmbientLightManager()

    var body: some View {
        Section {
            if let lux = light.luxEstimate {
                row("sun.max", "环境光（估算）", String(format: "约 %.0f lux · %@", lux, light.levelText))
                if let iso = light.iso {
                    row("camera.aperture", "ISO", String(format: "%.0f", iso))
                }
                if let ms = light.exposureMs {
                    row("timer", "曝光时长", String(format: "%.2f 毫秒", ms))
                }
            } else {
                row("sun.min", "状态", light.statusText)
            }
            if light.running {
                Button(role: .destructive) {
                    light.stop()
                } label: {
                    Label("停止读取", systemImage: "stop.circle")
                }
            } else {
                Button {
                    light.start()
                } label: {
                    Label("读取环境光", systemImage: "sun.max.fill")
                }
            }
        } header: {
            Text("环境光（估算）")
        } footer: {
            Text("iOS 不公开光线传感器数值，这里用后置摄像头曝光参数估算，只看强弱等级。读取时摄像头会工作，请勿遮挡镜头。")
        }
        .onDisappear { light.stop() }
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - CPU 占用率

final class CPUUsageManager: ObservableObject {
    @Published var usagePercent: Double?

    private var timer: Timer?
    private var previous: (busy: UInt64, total: UInt64)?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        previous = nil
    }

    private func sample() {
        guard let current = Self.readTicks() else { return }
        if let previous {
            let busyDelta = Double(current.busy &- previous.busy)
            let totalDelta = Double(current.total &- previous.total)
            if totalDelta > 0 {
                usagePercent = min(max(busyDelta / totalDelta * 100, 0), 100)
            }
        }
        previous = current
    }

    /// host_processor_info 读各核 tick，汇总 busy/total
    private static func readTicks() -> (busy: UInt64, total: UInt64)? {
        var cpuCount: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        // PROCESSOR_CPU_LOAD_INFO = 2
        let result = host_processor_info(mach_host_self(), 2,
                                         &cpuCount, &infoArray, &infoCount)
        guard result == KERN_SUCCESS, let info = infoArray else { return nil }
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.size))
        }
        // 每核 4 个 tick：user=0, system=1, idle=2, nice=3（CPU_STATE_*）
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for cpu in 0..<Int(cpuCount) {
            let base = cpu * 4
            let user = UInt64(UInt32(bitPattern: info[base + 0]))
            let system = UInt64(UInt32(bitPattern: info[base + 1]))
            let idle = UInt64(UInt32(bitPattern: info[base + 2]))
            let nice = UInt64(UInt32(bitPattern: info[base + 3]))
            busy += user + system + nice
            total += user + system + idle + nice
        }
        return (busy, total)
    }
}

// MARK: - 充电功率（私有接口，动态加载，读不到不崩溃）

struct ChargingPowerInfo {
    var adapterWatts: Double?
    var adapterVoltage: Double?   // 伏
    var adapterCurrent: Double?   // 安
    var batteryVoltage: Double?   // 伏
    var batteryCurrent: Double?   // 安，正=充电
    var temperatureC: Double?     // 摄氏度
    var cycleCount: Int?
    var designCapacity: Int?      // mAh
    var nominalCapacity: Int?     // mAh，当前满充容量
    var rawMaxCapacity: Int?      // mAh
    var rawCurrentCapacity: Int?  // mAh
    var isCharging: Bool?
    var externalConnected: Bool?
    // HID 传感器（v1.4 主力数据源）
    var inputVoltage: Double?     // USB-C 输入电压 V
    var inputCurrent: Double?     // USB-C 输入电流 A
    var wirelessVoltage: Double?  // 无线输入电压 V
    var wirelessCurrent: Double?  // 无线输入电流 A
    var chargerTempC: Double?     // 充电芯片温度
    var hottestTempC: Double?     // 最高温度传感器
    var hottestTempName: String?
    var sensorCount: Int = 0

    var inputWatts: Double? {
        if let v = inputVoltage, let a = inputCurrent, v > 0.5 { return v * a }
        if let v = wirelessVoltage, let a = wirelessCurrent, v > 0.5 { return v * a }
        return nil
    }

    /// 电池实时功率（瓦）= 电压 × 电流
    var batteryWatts: Double? {
        guard let v = batteryVoltage, let a = batteryCurrent else { return nil }
        return v * a
    }

    /// 健康度估算 = 当前满充 / 设计容量
    var healthPercent: Double? {
        guard let nominal = nominalCapacity ?? rawMaxCapacity,
              let design = designCapacity, design > 0 else { return nil }
        return Double(nominal) / Double(design) * 100
    }
}


// MARK: - HID 电源/温度传感器（参考 MiniWatts 开源项目 Apache-2.0 的读取方法）
//
// AppleSmartBattery 属性在沙盒里被系统过滤（真机全不可用），改走私有
// IOHIDEventSystemClient：电源页 0xff08（usage 2=电流 A，3=电压 V），
// 厂商页 0xff00 usage 5=温度 °C。服务 LocationID 是四字母 SMC 键
// （VQ0u/IQ0u=USB-C 输入，VQ1u/IQ1u=无线输入，IQ0B=进电池电流，
// VQ0l/VP0u=电池电压，gas gauge battery=电池温度，TQ0j/TQ0d=充电芯片温度）。
// 沙盒进程只能建一个 client，第二个起全返回 NaN，所以单例复用。

final class HIDPowerSensors {
    static let shared = HIDPowerSensors()

    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatchingFn = @convention(c) (CFTypeRef, CFDictionary?) -> Void
    private typealias CopyServicesFn = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatFn = @convention(c) (CFTypeRef, Int32) -> Double

    private struct Service {
        let ref: CFTypeRef
        let name: String
        let key: String
        let usage: Int
        let eventType: Int64
    }

    private let client: CFTypeRef?
    private let setMatching: SetMatchingFn?
    private let copyServices: CopyServicesFn?
    private let copyProperty: CopyPropertyFn?
    private let copyEvent: CopyEventFn?
    private let getFloat: GetFloatFn?
    private var services: [Service] = []
    private let lock = NSLock()

    private init() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
            client = nil; setMatching = nil; copyServices = nil
            copyProperty = nil; copyEvent = nil; getFloat = nil
            return
        }
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        let create = sym("IOHIDEventSystemClientCreate", CreateFn.self)
        setMatching = sym("IOHIDEventSystemClientSetMatching", SetMatchingFn.self)
        copyServices = sym("IOHIDEventSystemClientCopyServices", CopyServicesFn.self)
        copyProperty = sym("IOHIDServiceClientCopyProperty", CopyPropertyFn.self)
        copyEvent = sym("IOHIDServiceClientCopyEvent", CopyEventFn.self)
        getFloat = sym("IOHIDEventGetFloatValue", GetFloatFn.self)
        client = create?(kCFAllocatorDefault)?.takeRetainedValue()
        rescanLocked()
    }

    /// 每次读取前重扫：充电传感器插线后才出现。
    private func rescanLocked() {
        guard client != nil else { services = []; return }
        services = discover(page: 0xff08, usage: nil, eventType: 25)
            + discover(page: 0xff00, usage: 5, eventType: 15)
    }

    private func discover(page: Int, usage: Int?, eventType: Int64) -> [Service] {
        guard let client, let setMatching, let copyServices, let copyProperty else { return [] }
        var matching: [String: Any] = ["PrimaryUsagePage": page]
        if let usage { matching["PrimaryUsage"] = usage }
        setMatching(client, matching as CFDictionary)
        let refs = copyServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? []
        return refs.map { ref in
            let name = copyProperty(ref, "Product" as CFString)?
                .takeRetainedValue() as? String ?? "?"
            let location = (copyProperty(ref, "LocationID" as CFString)?
                .takeRetainedValue() as? NSNumber)?.uint32Value ?? 0
            let usageValue = (copyProperty(ref, "PrimaryUsage" as CFString)?
                .takeRetainedValue() as? NSNumber)?.intValue ?? 0
            return Service(ref: ref, name: name, key: Self.smcKey(location),
                           usage: usageValue, eventType: eventType)
        }
    }

    private static func smcKey(_ location: UInt32) -> String {
        let bytes = withUnsafeBytes(of: location.bigEndian) { Array($0) }
        guard location != 0, bytes.allSatisfy({ (0x20...0x7e).contains($0) }) else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// 读全部传感器并填入 ChargingPowerInfo 的 HID 字段；无数据返回 false。
    func fill(_ info: inout ChargingPowerInfo) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let copyEvent, let getFloat else { return false }
        rescanLocked()
        guard !services.isEmpty else { return false }

        // 同键/同名重复服务（iOS 27 双份发布）只取第一个有限值
        var byKey: [String: Double] = [:]
        var byName: [String: Double] = [:]
        var temps: [(name: String, value: Double)] = []
        var count = 0
        for service in services {
            guard let event = copyEvent(service.ref, service.eventType, 0, 0)?
                .takeRetainedValue() else { continue }
            let value = getFloat(event, Int32(service.eventType << 16))
            guard value.isFinite else { continue }
            count += 1
            if !service.key.isEmpty, byKey[service.key] == nil { byKey[service.key] = value }
            if byName[service.name] == nil { byName[service.name] = value }
            if service.usage == 5, (-40.0...150.0).contains(value) {
                temps.append((service.name, value))
            }
        }
        guard count > 0 else { return false }
        info.sensorCount = count

        func pick(_ key: String, _ name: String) -> Double? { byKey[key] ?? byName[name] }
        info.inputVoltage = pick("VQ0u", "Charger VQ0u")
        info.inputCurrent = pick("IQ0u", "Charger IQ0u")
        info.wirelessVoltage = byKey["VQ1u"]
        info.wirelessCurrent = byKey["IQ1u"]
        if info.batteryCurrent == nil { info.batteryCurrent = pick("IQ0B", "Charger IQ0B") }
        if info.batteryVoltage == nil {
            info.batteryVoltage = pick("VQ0l", "Charger VQ0l") ?? pick("VP0u", "PMU VP0u")
        }
        // 电池温度：gas gauge / battery 类传感器取中位数，避免单个异常值
        let batteryTemps = temps.filter {
            let n = $0.name.lowercased()
            return n.contains("gas gauge") || n.contains("battery")
        }.map(\.value).sorted()
        if !batteryTemps.isEmpty {
            info.temperatureC = batteryTemps[batteryTemps.count / 2]
        }
        info.chargerTempC = temps.first {
            $0.name.contains("TQ0j") || $0.name.contains("TQ0d")
        }?.value
        if let hottest = temps.max(by: { $0.value < $1.value }) {
            info.hottestTempC = hottest.value
            info.hottestTempName = hottest.name
        }
        return true
    }
}

enum ChargingPowerReader {
    private typealias MatchingFunc =
        @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    private typealias GetServiceFunc =
        @convention(c) (UInt32, UnsafeMutableRawPointer?) -> UInt32
    private typealias CreatePropertiesFunc =
        @convention(c) (UInt32, UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                        UnsafeRawPointer?, UInt32) -> Int32
    private typealias ReleaseFunc =
        @convention(c) (UInt32) -> Int32

    static func read() -> ChargingPowerInfo? {
        guard let handle = dlopen(
            "/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
            return nil
        }
        defer { dlclose(handle) }

        guard let matchingSym = dlsym(handle, "IOServiceMatching"),
              let getServiceSym = dlsym(handle, "IOServiceGetMatchingService"),
              let createPropsSym = dlsym(handle, "IORegistryEntryCreateCFProperties"),
              let releaseSym = dlsym(handle, "IOObjectRelease") else {
            return nil
        }
        let matching = unsafeBitCast(matchingSym, to: MatchingFunc.self)
        let getService = unsafeBitCast(getServiceSym, to: GetServiceFunc.self)
        let createProperties = unsafeBitCast(createPropsSym, to: CreatePropertiesFunc.self)
        let release = unsafeBitCast(releaseSym, to: ReleaseFunc.self)

        for serviceName in ["AppleSmartBattery", "IOPMPowerSource"] {
            guard let dict = matching(serviceName) else { continue }
            // matching 字典所有权被 getService 消费；master port 传 0（MACH_PORT_NULL）
            let service = getService(0, dict)
            guard service != 0 else { continue }
            defer { _ = release(service) }

            var rawProps: UnsafeMutableRawPointer?
            let kr = createProperties(service, &rawProps, nil, 0)
            guard kr == 0, let rawProps else { continue }
            let props = Unmanaged<CFDictionary>.fromOpaque(rawProps)
                .takeRetainedValue() as NSDictionary
            if let info = parse(props) {
                return info
            }
        }
        return nil
    }

    private static func parse(_ props: NSDictionary) -> ChargingPowerInfo? {
        var info = ChargingPowerInfo()
        var found = false

        if let adapter = props["AdapterDetails"] as? NSDictionary {
            if let watts = (adapter["Watts"] as? NSNumber)?.doubleValue {
                info.adapterWatts = watts
                found = true
            }
            if let mv = (adapter["AdapterVoltage"] as? NSNumber)?.doubleValue {
                info.adapterVoltage = mv / 1000.0
                found = true
            }
            if let ma = (adapter["Current"] as? NSNumber)?.doubleValue {
                info.adapterCurrent = ma / 1000.0
                found = true
            }
        }
        if let mv = (props["Voltage"] as? NSNumber)?.doubleValue {
            info.batteryVoltage = mv / 1000.0
            found = true
        }
        // InstantAmperage 是实时电流，优先；没有再用 Amperage
        let currentMA = (props["InstantAmperage"] as? NSNumber)?.doubleValue
            ?? (props["Amperage"] as? NSNumber)?.doubleValue
        if let ma = currentMA {
            info.batteryCurrent = ma / 1000.0
            found = true
        }
        if let temp = parseTemperature(props) {
            info.temperatureC = temp
            found = true
        }
        if let cycles = (props["CycleCount"] as? NSNumber)?.intValue {
            info.cycleCount = cycles
            found = true
        }
        if let design = (props["DesignCapacity"] as? NSNumber)?.intValue {
            info.designCapacity = design
            found = true
        }
        if let nominal = (props["NominalChargeCapacity"] as? NSNumber)?.intValue {
            info.nominalCapacity = nominal
            found = true
        }
        if let rawMax = (props["AppleRawMaxCapacity"] as? NSNumber)?.intValue {
            info.rawMaxCapacity = rawMax
            found = true
        }
        if let rawCurrent = (props["AppleRawCurrentCapacity"] as? NSNumber)?.intValue {
            info.rawCurrentCapacity = rawCurrent
            found = true
        }
        if let charging = props["IsCharging"] as? NSNumber {
            info.isCharging = charging.boolValue
            found = true
        }
        if let external = props["ExternalConnected"] as? NSNumber {
            info.externalConnected = external.boolValue
            found = true
        }
        return found ? info : nil
    }

    /// Temperature 字段单位各机型不一，做启发式换算到摄氏度：
    /// - 1000~6000：常见为 0.01°C（如 3012 → 30.12°C）
    /// - 200~400：可能是 0.1K（如 3031 不在此区间）或直接开尔文，减 273.15
    /// - -20~80：直接是摄氏度
    /// VirtualTemperature 同理兜底。换算结果明显离谱（<-20 或 >80）则丢弃。
    private static func parseTemperature(_ props: NSDictionary) -> Double? {
        let raw = (props["Temperature"] as? NSNumber)?.doubleValue
            ?? (props["VirtualTemperature"] as? NSNumber)?.doubleValue
        guard let raw else { return nil }
        let celsius: Double
        switch raw {
        case 1000...6000:
            celsius = raw / 100.0
        case 200...400:
            celsius = raw - 273.15
        case -20...80:
            celsius = raw
        default:
            return nil
        }
        guard celsius >= -20, celsius <= 80 else { return nil }
        return celsius
    }
}

// MARK: - 电池与充电分组（定时刷新）

final class ChargingPowerManager: ObservableObject {
    @Published var info: ChargingPowerInfo?
    @Published var attempted = false

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        // IOKit 读取很快，但放后台避免卡界面
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var result = ChargingPowerReader.read() ?? ChargingPowerInfo()
            let hidOK = HIDPowerSensors.shared.fill(&result)
            let registryUseful = result.cycleCount != nil || result.adapterWatts != nil
                || result.temperatureC != nil || result.batteryVoltage != nil
            let final: ChargingPowerInfo? = (hidOK || registryUseful) ? result : nil
            let result2 = final
            DispatchQueue.main.async {
                self?.info = result2
                self?.attempted = true
            }
        }
    }
}

struct BatteryChargingSection: View {
    @StateObject private var power = ChargingPowerManager()

    var body: some View {
        Section {
            row("battery.100", "电量", DeviceInfo.batteryLevelText)
            row("bolt", "状态", DeviceInfo.batteryStateText)
            row("battery.25", "低电量模式",
                ProcessInfo.processInfo.isLowPowerModeEnabled ? "已开启" : "未开启")
            powerRows
        } header: {
            Text("电池与充电")
        } footer: {
            Text("电量按 5% 步进显示。充电电压/电流/温度通过 HID 传感器读取；循环次数、健康度等系统过滤，读不到显示不可用。个别机型输入电流传感器只测一路，功率可能偏低。")
        }
        .onAppear { power.start() }
        .onDisappear { power.stop() }
    }

    @ViewBuilder
    private var powerRows: some View {
        if let info = power.info {
            row("bolt.fill", "充电输入功率", wattsText(info.inputWatts))
            row("bolt.horizontal", "充电输入电压",
                voltsText(info.inputVoltage ?? info.wirelessVoltage))
            row("bolt.horizontal", "充电输入电流",
                ampsText(info.inputCurrent ?? info.wirelessCurrent))
            if let rated = info.adapterWatts {
                row("bolt", "充电头额定功率", wattsText(rated))
            }
            row("waveform.path.ecg", "电池电压", voltsText(info.batteryVoltage))
            row("waveform.path.ecg", "电池电流", ampsText(info.batteryCurrent))
            row("bolt.fill", "电池功率", wattsText(info.batteryWatts))
            row("thermometer.medium", "电池温度", tempText(info.temperatureC))
            if info.chargerTempC != nil {
                row("thermometer.high", "充电芯片温度", tempText(info.chargerTempC))
            }
            if let hottest = info.hottestTempC {
                row("thermometer.high", "最高温度传感器",
                    tempText(hottest) + (info.hottestTempName.map { "（\($0)）" } ?? ""))
            }
            row("arrow.triangle.2.circlepath", "循环次数",
                info.cycleCount.map { "\($0) 次" } ?? "不可用")
            row("battery.100", "设计容量",
                info.designCapacity.map { "\($0) mAh" } ?? "不可用")
            row("battery.100", "当前满充容量",
                (info.nominalCapacity ?? info.rawMaxCapacity)
                    .map { "\($0) mAh" } ?? "不可用")
            if let current = info.rawCurrentCapacity {
                row("battery.50", "当前电量容量", "\(current) mAh")
            }
            row("heart.text.square", "健康度（估算）",
                info.healthPercent.map { String(format: "%.1f%%", $0) } ?? "不可用")
        } else {
            row("bolt.slash", "充电功率",
                power.attempted ? "不可用（需私有权限）" : "读取中…")
            row("thermometer.medium", "电池温度",
                power.attempted ? "不可用" : "读取中…")
            row("arrow.triangle.2.circlepath", "循环次数",
                power.attempted ? "不可用" : "读取中…")
        }
    }

    private func wattsText(_ value: Double?) -> String {
        value.map { String(format: "%.1f W", $0) } ?? "不可用"
    }

    private func voltsText(_ value: Double?) -> String {
        value.map { String(format: "%.2f V", $0) } ?? "不可用"
    }

    private func ampsText(_ value: Double?) -> String {
        value.map { String(format: "%.2f A", $0) } ?? "不可用"
    }

    private func tempText(_ value: Double?) -> String {
        value.map { String(format: "%.1f °C", $0) } ?? "不可用"
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}
