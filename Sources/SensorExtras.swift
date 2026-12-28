import SwiftUI
import CoreLocation
import CoreMotion
import AVFoundation

// MARK: - 指南针

final class CompassManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var heading: Double?
    @Published var statusText = "未开启"
    @Published var running = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 2
    }

    func start() {
        guard CLLocationManager.headingAvailable() else {
            statusText = "此设备不支持指南针"
            return
        }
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
        manager.stopUpdatingHeading()
        running = false
        statusText = "已停止"
    }

    private func begin() {
        running = true
        statusText = "读取中…"
        manager.startUpdatingHeading()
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
                         didUpdateHeading newHeading: CLHeading) {
        if newHeading.trueHeading >= 0 {
            heading = newHeading.trueHeading
        } else if newHeading.magneticHeading >= 0 {
            heading = newHeading.magneticHeading
        }
        if heading != nil { statusText = "已读取" }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        statusText = "读取失败：\(error.localizedDescription)"
    }
}

struct CompassSection: View {
    @StateObject private var compass = CompassManager()

    var body: some View {
        GlassSection(title: "指南针", icon: "safari", tint: .red,
                     footer: "点击开始后才会请求定位权限。远离磁铁和电器读数更准。") {
            if let heading = compass.heading {
                HStack { Spacer(); dial(heading); Spacer() }
                    .padding(.vertical, 6)
                HStack {
                    Spacer()
                    StatusPill(text: String(format: "%.0f° %@", heading, directionText(heading)),
                               icon: "safari", tint: .red)
                    Spacer()
                }
            } else {
                GlassRow(icon: "safari", title: "状态", value: compass.statusText)
            }
            if compass.running {
                Button(role: .destructive) { compass.stop() } label: {
                    Label("停止指南针", systemImage: "stop.circle").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { compass.start() } label: {
                    Label("开启指南针", systemImage: "safari").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
        }
        .onDisappear { compass.stop() }
    }

    private func dial(_ heading: Double) -> some View {
        ZStack {
            Circle()
                .fill(DS.tileFill)
            Circle()
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
            ForEach(0..<12, id: \.self) { i in
                Rectangle()
                    .fill(Color.primary.opacity(i % 3 == 0 ? 0.4 : 0.15))
                    .frame(width: 2, height: i % 3 == 0 ? 12 : 7)
                    .offset(y: -78)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Text("北").font(.caption.bold()).foregroundStyle(.red).offset(y: -58)
            Text("东").font(.caption).foregroundStyle(.secondary).offset(x: 58)
            Text("南").font(.caption).foregroundStyle(.secondary).offset(y: 58)
            Text("西").font(.caption).foregroundStyle(.secondary).offset(x: -58)
            // 指针指向当前朝向
            Image(systemName: "location.north.fill")
                .font(.title)
                .foregroundStyle(.red)
                .rotationEffect(.degrees(heading))
                .animation(.easeOut(duration: 0.2), value: heading)
        }
        .frame(width: 180, height: 180)
    }

    private func directionText(_ heading: Double) -> String {
        let directions = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
        return directions[Int((heading + 22.5) / 45.0) % 8]
    }
}

// MARK: - 噪音计

final class NoiseManager: ObservableObject {
    @Published var decibels: Double?
    @Published var statusText = "未开启"
    @Published var running = false

    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    func start() {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                if granted {
                    self?.begin()
                } else {
                    self?.statusText = "麦克风权限被拒绝，请到设置里开启"
                }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        running = false
        decibels = nil
        statusText = "已停止"
    }

    private func begin() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("noise-meter.caf")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatAppleIMA4),
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            recorder.record()
            self.recorder = recorder
            running = true
            statusText = "测量中"
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.poll()
            }
            poll()
        } catch {
            statusText = "麦克风不可用"
        }
    }

    private func poll() {
        guard let recorder else { return }
        recorder.updateMeters()
        let power = Double(recorder.averagePower(forChannel: 0)) // dBFS，-160~0
        // 粗略换算声压级：dBFS + 约 90（未校准，只看强弱）
        decibels = max(power + 90, 0)
    }

    var levelText: String {
        guard let db = decibels else { return "未知" }
        switch db {
        case ..<40: return "安静"
        case ..<60: return "正常交谈"
        case ..<80: return "较吵"
        case ..<100: return "很吵"
        default: return "极吵，注意听力"
        }
    }
}

struct NoiseSection: View {
    @StateObject private var noise = NoiseManager()

    var body: some View {
        GlassSection(title: "噪音计", icon: "ear", tint: .orange,
                     footer: "用麦克风估算分贝，未校准只看强弱。点击开始后才会请求麦克风权限，不保存录音。") {
            if let db = noise.decibels {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.0f", db))
                        .dsNumber(size: 44, weight: .bold)
                        .contentTransition(.numericText())
                    Text("分贝 · \(noise.levelText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                BarGauge(label: "声级", valueText: noise.levelText,
                         fraction: db / 120,
                         tint: db < 60 ? .green : (db < 85 ? .orange : .red))
            } else {
                GlassRow(icon: "ear", title: "状态", value: noise.statusText)
            }
            if noise.running {
                Button(role: .destructive) { noise.stop() } label: {
                    Label("停止测量", systemImage: "stop.circle").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { noise.start() } label: {
                    Label("测量噪音", systemImage: "ear").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
        }
        .onDisappear { noise.stop() }
    }
}

// MARK: - 步数

final class StepManager: ObservableObject {
    @Published var steps: Int?
    @Published var distanceMeters: Double?
    @Published var statusText = "未开启"
    @Published var running = false

    private let pedometer = CMPedometer()

    func start() {
        guard CMPedometer.isStepCountingAvailable() else {
            statusText = "此设备不支持计步"
            return
        }
        guard !running else { return }
        running = true
        statusText = "读取中…"
        let startOfDay = Calendar.current.startOfDay(for: Date())
        pedometer.queryPedometerData(from: startOfDay, to: Date()) { [weak self] data, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let data {
                    self.apply(data)
                } else if error != nil {
                    self.statusText = "读取失败，请允许「运动与健身」权限"
                    self.running = false
                }
            }
        }
        pedometer.startUpdates(from: startOfDay) { [weak self] data, _ in
            DispatchQueue.main.async {
                if let data { self?.apply(data) }
            }
        }
    }

    func stop() {
        pedometer.stopUpdates()
        running = false
        statusText = "已停止"
    }

    private func apply(_ data: CMPedometerData) {
        steps = data.numberOfSteps.intValue
        distanceMeters = data.distance?.doubleValue
        statusText = "已读取"
    }
}

struct StepSection: View {
    @StateObject private var step = StepManager()

    var body: some View {
        GlassSection(title: "步数", icon: "figure.walk", tint: .green,
                     footer: "今日步数与距离，点击开始后才会请求「运动与健身」权限。") {
            if let steps = step.steps {
                HStack(spacing: 10) {
                    MetricTile(icon: "figure.walk", label: "今日步数",
                               value: "\(steps) 步", tint: .green)
                    if let distance = step.distanceMeters {
                        MetricTile(icon: "ruler", label: "今日距离",
                                   value: distance >= 1000
                                       ? String(format: "%.2f 公里", distance / 1000)
                                       : String(format: "%.0f 米", distance),
                                   tint: .teal)
                    }
                }
            } else {
                GlassRow(icon: "figure.walk", title: "状态", value: step.statusText)
            }
            if step.running {
                Button(role: .destructive) { step.stop() } label: {
                    Label("停止读取", systemImage: "stop.circle").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glass).tint(.red).padding(.top, 4)
            } else {
                Button { step.start() } label: {
                    Label("读取今日步数", systemImage: "figure.walk").frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.glassProminent).tint(.blue).padding(.top, 4)
            }
        }
        .onDisappear { step.stop() }
    }
}

// MARK: - 气压趋势曲线

struct PressureTrendChart: View {
    let samples: [Double]

    var body: some View {
        GeometryReader { geo in
            let minValue = samples.min() ?? 0
            let maxValue = samples.max() ?? 1
            let span = max(maxValue - minValue, 0.05)
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let y = geo.size.height * CGFloat(i) / 2
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                }
                Path { path in
                    guard samples.count >= 2 else { return }
                    for (index, value) in samples.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(samples.count - 1)
                        let y = geo.size.height
                            - geo.size.height * CGFloat((value - minValue) / span) * 0.85
                            - geo.size.height * 0.075
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.cyan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}


// MARK: - 气泡水平仪（工具页检测组）

final class LevelManager: ObservableObject {
    @Published var gravity: (x: Double, y: Double) = (0, 0)
    @Published var roll: Double?
    @Published var pitch: Double?
    @Published var available = true

    private let motion = CMMotionManager()
    private var running = false
    private var lastPublish = Date.distantPast

    func start() {
        guard !running else { return }
        running = true
        available = motion.isDeviceMotionAvailable
        guard available else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let now = Date()
            guard now.timeIntervalSince(self.lastPublish) >= 0.1 else { return }
            self.lastPublish = now
            let gx = (data.gravity.x * 200).rounded() / 200
            let gy = (data.gravity.y * 200).rounded() / 200
            if abs(self.gravity.x - gx) >= 0.005 || abs(self.gravity.y - gy) >= 0.005 {
                self.gravity = (gx, gy)
            }
            let toDeg = 180.0 / Double.pi
            let roll = (data.attitude.roll * toDeg * 2).rounded() / 2
            let pitch = (data.attitude.pitch * toDeg * 2).rounded() / 2
            if self.roll != roll { self.roll = roll }
            if self.pitch != pitch { self.pitch = pitch }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        motion.stopDeviceMotionUpdates()
    }
}

struct LevelSection: View {
    @StateObject private var level = LevelManager()

    var body: some View {
        GlassSection(title: "水平仪", icon: "level", tint: .teal,
                     footer: "把手机平放，气泡居中即水平。") {
            if level.available {
                HStack { Spacer(); bubble; Spacer() }
                    .padding(.vertical, 6)
                HStack(spacing: 10) {
                    AxisTile(axis: "左右倾斜", value: angleText(level.roll), tint: .teal)
                    AxisTile(axis: "前后倾斜", value: angleText(level.pitch), tint: .cyan)
                }
            } else {
                GlassRow(icon: "level", title: "状态", value: "此设备不支持", tint: .gray)
            }
        }
        .onAppear { level.start() }
        .onDisappear { level.stop() }
    }

    private var bubble: some View {
        let diameter: CGFloat = 190
        let bubbleSize: CGFloat = 38
        let maxOffset: CGFloat = (diameter - bubbleSize) / 2 - 6
        let dx = CGFloat(min(max(-level.gravity.x, -1), 1)) * maxOffset
        let dy = CGFloat(min(max(level.gravity.y, -1), 1)) * maxOffset
        let centered = abs(level.gravity.x) < 0.02 && abs(level.gravity.y) < 0.02
        return ZStack {
            Circle().fill(DS.tileFill)
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 1)
                .frame(width: diameter * 0.55, height: diameter * 0.55)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: diameter, height: 1)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: diameter)
            Circle().stroke(centered ? Color.green : Color.primary.opacity(0.35), lineWidth: 2)
                .frame(width: bubbleSize + 8, height: bubbleSize + 8)
            Circle().fill(centered ? Color.green : Color.blue)
                .frame(width: bubbleSize, height: bubbleSize)
                .offset(x: dx, y: dy)
        }
        .frame(width: diameter, height: diameter)
        .background(Color(uiColor: .systemGroupedBackground), in: Circle())
        .overlay(Circle().strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5))
    }

    private func angleText(_ value: Double?) -> String {
        value.map { String(format: "%.1f°", $0) } ?? "读取中…"
    }
}
