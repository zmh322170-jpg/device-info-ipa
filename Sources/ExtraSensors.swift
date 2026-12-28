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
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 5
        manager.headingFilter = 2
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
        GlassSection(title: "GPS", icon: "location.fill", tint: .blue,
                     footer: "点击开始后才会请求定位权限。室内信号弱时精度较差。") {
            if let loc = gps.location {
                HStack(spacing: 10) {
                    MetricTile(icon: "location", label: "纬度",
                               value: String(format: "%.6f", loc.coordinate.latitude), tint: .red)
                    MetricTile(icon: "location", label: "经度",
                               value: String(format: "%.6f", loc.coordinate.longitude), tint: .orange)
                }
                if loc.verticalAccuracy >= 0 {
                    GlassDivider()
                    GlassRow(icon: "mountain.2", title: "海拔", value: String(format: "%.1f 米", loc.altitude), tint: .teal)
                }
                if loc.speed >= 0 {
                    GlassDivider()
                    GlassRow(icon: "speedometer", title: "速度", value: speedText(loc.speed), tint: .blue)
                }
                if loc.horizontalAccuracy >= 0 {
                    GlassDivider()
                    GlassRow(icon: "scope", title: "水平精度", value: String(format: "±%.1f 米", loc.horizontalAccuracy), tint: .purple)
                }
                if gps.heading != nil {
                    GlassDivider()
                    GlassRow(icon: "safari", title: "航向", value: headingText, tint: .indigo)
                }
            } else {
                GlassRow(icon: "location.slash", title: "状态", value: gps.statusText, tint: .gray)
            }
            if gps.running {
                Button(role: .destructive) { gps.stop() } label: {
                    Label("停止定位", systemImage: "stop.circle").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { gps.start() } label: {
                    Label("开始定位", systemImage: "location.fill").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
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
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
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
        GlassSection(title: "环境光（估算）", icon: "sun.max.fill", tint: .yellow,
                     footer: "iOS 不公开光线传感器数值，这里用后置摄像头曝光参数估算，只看强弱等级。读取时摄像头会工作，请勿遮挡镜头。") {
            if let lux = light.luxEstimate {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.0f", lux))
                        .dsNumber(size: 36, weight: .bold)
                    Text("lux · \(light.levelText)")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                }
                if let iso = light.iso {
                    GlassDivider()
                    GlassRow(icon: "camera.aperture", title: "ISO", value: String(format: "%.0f", iso), tint: .orange)
                }
                if let ms = light.exposureMs {
                    GlassDivider()
                    GlassRow(icon: "timer", title: "曝光时长", value: String(format: "%.2f 毫秒", ms), tint: .pink)
                }
            } else {
                GlassRow(icon: "sun.min", title: "状态", value: light.statusText, tint: .gray)
            }
            if light.running {
                Button(role: .destructive) { light.stop() } label: {
                    Label("停止读取", systemImage: "stop.circle").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { light.start() } label: {
                    Label("读取环境光", systemImage: "sun.max.fill").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
        }
        .onDisappear { light.stop() }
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
                let value = (min(max(busyDelta / totalDelta * 100, 0), 100)).rounded()
                if usagePercent != value { usagePercent = value }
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

// MARK: - 电池与温度传感器数据

struct ChargingPowerInfo: Equatable {
    var batteryVoltage: Double?
    /// 原始进电池电流（A，正=充电）。未充电时系统读数为 0，且没有放电传感器。
    var batteryCurrent: Double?
    /// 电池温度：gas gauge 四键中位数。
    var batteryTemperatureC: Double?
    /// 电池热点：TG0B 明显高于中位数时才有值。
    var batteryHotspotC: Double?
    var chargerTemperatureC: Double?
    /// PMU die 探头组最高温（排除 tcal 校准常数），不是 CPU/芯片温度。
    var pmuDieMaxC: Double?
    /// 只有真机原始清单确实读到 NAND 探头时才有值。
    var storageTemperatureC: Double?
    var temperatureSensors: [TempSensorReading] = []

    var chargingPowerW: Double? {
        guard let voltage = batteryVoltage, let current = batteryCurrent,
              current > 0.005 else { return nil }
        return voltage * current
    }
}

struct TempSensorReading: Identifiable, Equatable {
    let name: String
    let key: String
    let value: Double
    var id: String { key.isEmpty ? name : key }
    var isCalibrationConstant: Bool {
        key == "TP0Z" || name.lowercased().contains("tcal")
    }
}

// MARK: - HID 电源/温度传感器
// 读法参考 MiniWatts（Apache-2.0）公开说明并按真机核实结论修正：
// 电源页 0xff08 usage 2=电流、3=电压；温度页 0xff00 usage 5。
// 每种 matching 单独复制并立即读取，不改 matching 后再读旧服务。
// 同键双份服务取平均；IQ0B/VQ0l 连读 4 次再平均减抖动。

final class HIDPowerSensors {
    static let shared = HIDPowerSensors()

    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatchingFn = @convention(c) (CFTypeRef, CFDictionary?) -> Void
    private typealias CopyServicesFn = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatFn = @convention(c) (CFTypeRef, Int32) -> Double

    private struct Reading {
        let name: String
        let key: String
        let usage: Int
        let value: Double
    }

    private let client: CFTypeRef?
    private let setMatching: SetMatchingFn?
    private let copyServices: CopyServicesFn?
    private let copyProperty: CopyPropertyFn?
    private let copyEvent: CopyEventFn?
    private let getFloat: GetFloatFn?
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
    }

    private func readMatching(page: Int, usage: Int, eventType: Int64) -> [Reading] {
        guard let client, let setMatching, let copyServices,
              let copyProperty, let copyEvent, let getFloat else { return [] }
        let matching: [String: Any] = ["PrimaryUsagePage": page, "PrimaryUsage": usage]
        setMatching(client, matching as CFDictionary)
        let refs = copyServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? []
        var readings: [Reading] = []
        readings.reserveCapacity(refs.count)
        for ref in refs {
            let name = copyProperty(ref, "Product" as CFString)?
                .takeRetainedValue() as? String ?? "?"
            let location = (copyProperty(ref, "LocationID" as CFString)?
                .takeRetainedValue() as? NSNumber)?.uint32Value ?? 0
            let key = Self.smcKey(location)
            let repeats = (key == "IQ0B" || key == "VQ0l"
                           || name == "Charger IQ0B" || name == "Charger VQ0l") ? 4 : 1
            var values: [Double] = []
            for _ in 0..<repeats {
                guard let event = copyEvent(ref, eventType, 0, 0)?
                    .takeRetainedValue() else { continue }
                let value = getFloat(event, Int32(eventType << 16))
                if value.isFinite, abs(value) < 1000 { values.append(value) }
            }
            guard !values.isEmpty else { continue }
            readings.append(Reading(name: name, key: key, usage: usage,
                                    value: values.reduce(0, +) / Double(values.count)))
        }
        return readings
    }

    private static func smcKey(_ location: UInt32) -> String {
        let bytes = withUnsafeBytes(of: location.bigEndian) { Array($0) }
        guard location != 0, bytes.allSatisfy({ (0x20...0x7e).contains($0) }) else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    private static func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    func read() -> ChargingPowerInfo? {
        lock.lock()
        defer { lock.unlock() }
        let currents = readMatching(page: 0xff08, usage: 2, eventType: 25)
        let voltages = readMatching(page: 0xff08, usage: 3, eventType: 25)
        let temperatures = readMatching(page: 0xff00, usage: 5, eventType: 15)
            .filter { (-40.0...150.0).contains($0.value) }
        guard !currents.isEmpty || !voltages.isEmpty || !temperatures.isEmpty else {
            return nil
        }

        var info = ChargingPowerInfo()
        info.batteryCurrent = Self.average(currents.filter {
            $0.key == "IQ0B" || $0.name == "Charger IQ0B"
        }.map(\.value))
        info.batteryVoltage = Self.average(voltages.filter {
            $0.key == "VQ0l" || $0.name == "Charger VQ0l"
        }.map(\.value)) ?? Self.average(voltages.filter {
            $0.key == "VP0u" || $0.name == "PMU VP0u"
        }.map(\.value))

        // 同键/同名双份服务平均，原始清单每个探头只出现一次。
        var grouped: [String: [Reading]] = [:]
        for reading in temperatures {
            let id = reading.key.isEmpty ? reading.name : reading.key
            grouped[id, default: []].append(reading)
        }
        let sensors = grouped.values.compactMap { group -> TempSensorReading? in
            guard let first = group.first,
                  let value = Self.average(group.map(\.value)) else { return nil }
            return TempSensorReading(name: first.name, key: first.key, value: value)
        }.sorted {
            if $0.name == $1.name { return $0.key < $1.key }
            return $0.name < $1.name
        }
        info.temperatureSensors = sensors

        let gauge = sensors.filter {
            ["TG0B", "TG0C", "TG0H", "TG0V"].contains($0.key)
                || $0.name.lowercased().contains("gas gauge")
        }
        info.batteryTemperatureC = Self.median(gauge.map(\.value))
        if let median = info.batteryTemperatureC,
           let hotspot = gauge.first(where: { $0.key == "TG0B" })?.value,
           hotspot > median + 1.5 {
            info.batteryHotspotC = hotspot
        }
        info.chargerTemperatureC = sensors.first {
            $0.key == "TQ0j" || $0.name == "Charger TQ0j"
        }?.value
        info.pmuDieMaxC = sensors.filter {
            let name = $0.name.lowercased()
            return !$0.isCalibrationConstant
                && (name.contains("pmu tdie") || name.contains("tdie"))
        }.map(\.value).max()
        info.storageTemperatureC = sensors.first {
            $0.name.lowercased().contains("nand")
        }?.value
        return info
    }
}

final class ChargingPowerManager: ObservableObject {
    @Published var info: ChargingPowerInfo?
    @Published var attempted = false

    private var timer: Timer?
    private let queue = DispatchQueue(label: "deviceinfo.power", qos: .utility)
    private var sampling = false

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refreshOnce() { sample() }

    private func sample() {
        guard !sampling else { return }
        sampling = true
        queue.async { [weak self] in
            let current = HIDPowerSensors.shared.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.sampling = false
                self.attempted = true
                if self.info != current { self.info = current }
            }
        }
    }
}

// MARK: - 电池详情

struct BatteryDetailSection: View {
    @ObservedObject var power: ChargingPowerManager

    var body: some View {
        let info = power.info
        GlassSection(title: "电池", icon: "battery.100", tint: .green,
                     footer: "充电电流按约定显示为负数，并显示实时功率；这台机没有放电电流传感器，未充电不编造正数。") {
            if let voltage = info?.batteryVoltage {
                GlassRow(icon: "bolt.fill", title: "电压",
                         value: String(format: "%.2f V", voltage), tint: .yellow)
                GlassDivider()
            }
            currentRow(info)
            if let temp = info?.batteryTemperatureC {
                GlassDivider()
                GlassRow(icon: "thermometer.medium", title: "电池温度",
                         value: String(format: "%.1f °C", temp),
                         tint: temp >= 42 ? .red : (temp >= 38 ? .orange : .green))
            }
            if let hotspot = info?.batteryHotspotC {
                GlassDivider()
                GlassRow(icon: "thermometer.high", title: "电池热点",
                         value: String(format: "%.1f °C", hotspot), tint: .orange)
            }
            if let temp = info?.chargerTemperatureC {
                GlassDivider()
                GlassRow(icon: "bolt.batteryblock", title: "充电芯片温度",
                         value: String(format: "%.1f °C", temp), tint: .purple)
            }
            if let temp = info?.pmuDieMaxC {
                GlassDivider()
                GlassRow(icon: "cpu", title: "电源管理 PMU die 最高温",
                         value: String(format: "%.1f °C", temp), tint: .orange)
                Text("PMU 探头组读数，不是 CPU/GPU 芯片温度；已排除 tcal 校准常数。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if info == nil {
                GlassDivider()
                GlassRow(icon: "battery.0", title: "状态",
                         value: power.attempted ? "读不到电池传感器" : "读取中…",
                         tint: .gray)
            }
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }

    @ViewBuilder
    private func currentRow(_ info: ChargingPowerInfo?) -> some View {
        let state = UIDevice.current.batteryState
        let plugged = state == .charging || state == .full
        if !plugged {
            GlassRow(icon: "powerplug", title: "电流", value: "未充电", tint: .gray)
        } else if let current = info?.batteryCurrent, current > 0.005 {
            GlassRow(icon: "arrow.left.arrow.right", title: "充电电流",
                     value: String(format: "%.2f A", -abs(current)), tint: .green)
            if let watts = info?.chargingPowerW {
                GlassDivider()
                GlassRow(icon: "bolt.fill", title: "实时充电功率",
                         value: String(format: "%.1f W", watts), tint: .yellow)
            }
        } else if state == .full {
            GlassRow(icon: "checkmark.circle", title: "电流",
                     value: "已充满", tint: .green)
        } else {
            GlassRow(icon: "arrow.left.arrow.right", title: "充电电流",
                     value: "读取中…", tint: .gray)
        }
    }
}

// MARK: - 温度传感器原始清单

struct RawSensorListView: View {
    @StateObject private var power = ChargingPowerManager()
    @State private var copied = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: DS.cardSpacing) {
                GlassSection(title: "全部温度探头", icon: "list.bullet.rectangle",
                             tint: .orange,
                             footer: "真机原始读数，用于核对 NAND、TQ0d 等探头是否存在。tcal 是校准常数，不是温度。") {
                    if let sensors = power.info?.temperatureSensors, !sensors.isEmpty {
                        ForEach(Array(sensors.enumerated()), id: \.element.id) { index, sensor in
                            if index > 0 { GlassDivider() }
                            GlassRow(icon: sensor.isCalibrationConstant
                                     ? "exclamationmark.triangle" : "thermometer.medium",
                                     title: sensor.key.isEmpty
                                     ? sensor.name : "\(sensor.name) · \(sensor.key)",
                                     value: sensor.isCalibrationConstant
                                     ? String(format: "%.1f（校准常数）", sensor.value)
                                     : String(format: "%.1f °C", sensor.value),
                                     tint: sensor.isCalibrationConstant ? .gray : .orange)
                        }
                    } else {
                        GlassRow(icon: "thermometer.medium", title: "状态",
                                 value: power.attempted ? "读不到温度探头" : "读取中…",
                                 tint: .gray)
                    }
                    Button { power.refreshOnce() } label: {
                        Label("重新读取", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.glass)
                    Button {
                        UIPasteboard.general.string = rawText
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制原始清单",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(power.info?.temperatureSensors.isEmpty != false)
                }
            }
            .padding(.horizontal, DS.pagePadding)
            .padding(.vertical, 8)
        }
        .glassPageBackground()
        .navigationTitle("传感器原始清单")
        .onAppear { power.refreshOnce() }
    }

    private var rawText: String {
        (power.info?.temperatureSensors ?? []).map {
            "\($0.name)\t\($0.key)\t\(String(format: "%.2f", $0.value))"
        }.joined(separator: "\n")
    }
}
