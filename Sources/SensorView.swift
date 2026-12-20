import SwiftUI
import CoreMotion

// MARK: - 传感器数据

final class SensorManager: ObservableObject {
    // 加速度计（g）
    @Published var accel: (x: Double, y: Double, z: Double)?
    // 陀螺仪（rad/s）
    @Published var gyro: (x: Double, y: Double, z: Double)?
    // 姿态角（度）
    @Published var attitude: (roll: Double, pitch: Double, yaw: Double)?
    // 磁力计（µT）
    @Published var magnetic: (x: Double, y: Double, z: Double)?
    // 重力方向（水平仪用）
    @Published var gravity: (x: Double, y: Double) = (0, 0)
    // 气压（kPa）与相对海拔变化（米）
    @Published var pressure: Double?
    @Published var relativeAltitude: Double?

    @Published var accelAvailable = true
    @Published var gyroAvailable = true
    @Published var motionAvailable = true
    @Published var magnetAvailable = true
    @Published var altimeterAvailable = true

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private var running = false

    func start() {
        guard !running else { return }
        running = true

        accelAvailable = motion.isAccelerometerAvailable
        gyroAvailable = motion.isGyroAvailable
        motionAvailable = motion.isDeviceMotionAvailable
        magnetAvailable = motion.isMagnetometerAvailable
        altimeterAvailable = CMAltimeter.isRelativeAltitudeAvailable()

        let interval = 0.1 // 约 10Hz

        if accelAvailable {
            motion.accelerometerUpdateInterval = interval
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let a = data?.acceleration else { return }
                self?.accel = (a.x, a.y, a.z)
            }
        }

        if gyroAvailable {
            motion.gyroUpdateInterval = interval
            motion.startGyroUpdates(to: .main) { [weak self] data, _ in
                guard let r = data?.rotationRate else { return }
                self?.gyro = (r.x, r.y, r.z)
            }
        }

        if motionAvailable {
            motion.deviceMotionUpdateInterval = interval
            motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
                guard let d = data else { return }
                let toDeg = 180.0 / Double.pi
                self?.attitude = (d.attitude.roll * toDeg,
                                  d.attitude.pitch * toDeg,
                                  d.attitude.yaw * toDeg)
                self?.gravity = (d.gravity.x, d.gravity.y)
                let field = d.magneticField.field
                self?.magnetic = (field.x, field.y, field.z)
            }
        } else if magnetAvailable {
            // 无设备姿态融合时退回原始磁力计
            motion.magnetometerUpdateInterval = interval
            motion.startMagnetometerUpdates(to: .main) { [weak self] data, _ in
                guard let f = data?.magneticField else { return }
                self?.magnetic = (f.x, f.y, f.z)
            }
        }

        if altimeterAvailable {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let d = data else { return }
                self?.pressure = d.pressure.doubleValue
                self?.relativeAltitude = d.relativeAltitude.doubleValue
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        motion.stopAccelerometerUpdates()
        motion.stopGyroUpdates()
        motion.stopDeviceMotionUpdates()
        motion.stopMagnetometerUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }
}

// MARK: - 界面

struct SensorView: View {
    @StateObject private var sensors = SensorManager()

    var body: some View {
        NavigationStack {
            List {
                levelSection
                accelSection
                gyroSection
                attitudeSection
                magneticSection
                altimeterSection
                GPSSection()
                AmbientLightSection()
            }
            .navigationTitle("传感器")
        }
        .onAppear { sensors.start() }
        .onDisappear { sensors.stop() }
    }

    // MARK: 气泡水平仪

    private var levelSection: some View {
        Section {
            HStack {
                Spacer()
                bubbleLevel
                Spacer()
            }
            .padding(.vertical, 8)
            row("angle", "左右倾斜 roll", attitudeText(sensors.attitude?.roll))
            row("angle", "前后倾斜 pitch", attitudeText(sensors.attitude?.pitch))
        } header: {
            Text("气泡水平仪")
        } footer: {
            Text("把手机平放，气泡居中即水平。")
        }
    }

    private var bubbleLevel: some View {
        let diameter: CGFloat = 180
        let bubble: CGFloat = 36
        let maxOffset: CGFloat = (diameter - bubble) / 2 - 4
        // 气泡往高的一侧跑，与重力分量反向
        let dx = CGFloat(clamp(-sensors.gravity.x, -1, 1)) * maxOffset
        let dy = CGFloat(clamp(sensors.gravity.y, -1, 1)) * maxOffset
        let centered = abs(sensors.gravity.x) < 0.02 && abs(sensors.gravity.y) < 0.02

        return ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.4), lineWidth: 2)
            Circle()
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                .frame(width: diameter * 0.55, height: diameter * 0.55)
            // 十字线
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(width: diameter, height: 1)
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(width: 1, height: diameter)
            // 中心圈
            Circle()
                .stroke(centered ? Color.green : Color.secondary.opacity(0.5), lineWidth: 2)
                .frame(width: bubble + 8, height: bubble + 8)
            // 气泡
            Circle()
                .fill((centered ? Color.green : Color.accentColor).opacity(0.75))
                .frame(width: bubble, height: bubble)
                .offset(x: dx, y: dy)
                .animation(.easeOut(duration: 0.12), value: dx)
                .animation(.easeOut(duration: 0.12), value: dy)
        }
        .frame(width: diameter, height: diameter)
    }

    // MARK: 各传感器分组

    private var accelSection: some View {
        Section("加速度计（g）") {
            if sensors.accelAvailable {
                row("move.3d", "X", fmt(sensors.accel?.x))
                row("move.3d", "Y", fmt(sensors.accel?.y))
                row("move.3d", "Z", fmt(sensors.accel?.z))
            } else {
                unavailableRow
            }
        }
    }

    private var gyroSection: some View {
        Section("陀螺仪（rad/s）") {
            if sensors.gyroAvailable {
                row("gyroscope", "X", fmt(sensors.gyro?.x))
                row("gyroscope", "Y", fmt(sensors.gyro?.y))
                row("gyroscope", "Z", fmt(sensors.gyro?.z))
            } else {
                unavailableRow
            }
        }
    }

    private var attitudeSection: some View {
        Section("设备姿态（度）") {
            if sensors.motionAvailable {
                row("rotate.3d", "横滚 roll", attitudeText(sensors.attitude?.roll))
                row("rotate.3d", "俯仰 pitch", attitudeText(sensors.attitude?.pitch))
                row("rotate.3d", "偏航 yaw", attitudeText(sensors.attitude?.yaw))
            } else {
                unavailableRow
            }
        }
    }

    private var magneticSection: some View {
        Section {
            if sensors.magnetAvailable || sensors.motionAvailable {
                row("magnet", "X", fmt(sensors.magnetic?.x, digits: 1))
                row("magnet", "Y", fmt(sensors.magnetic?.y, digits: 1))
                row("magnet", "Z", fmt(sensors.magnetic?.z, digits: 1))
                row("magnet", "总强度", magneticTotalText)
            } else {
                unavailableRow
            }
        } header: {
            Text("磁力计（µT）")
        } footer: {
            Text("原始磁场数值，靠近磁铁或电器会明显变化。")
        }
    }

    private var altimeterSection: some View {
        Section {
            if sensors.altimeterAvailable {
                row("gauge.medium", "气压", pressureText)
                row("mountain.2", "相对海拔变化", altitudeText)
            } else {
                unavailableRow
            }
        } header: {
            Text("气压计")
        } footer: {
            Text("相对海拔以打开本页时的高度为零点，上下楼梯可看到变化。首次使用需允许「运动与健身」权限。")
        }
    }

    // MARK: 辅助

    private var unavailableRow: some View {
        row("exclamationmark.triangle", "状态", "不可用")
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

    private func fmt(_ value: Double?, digits: Int = 3) -> String {
        guard let value else { return "读取中…" }
        return String(format: "%.\(digits)f", value)
    }

    private func attitudeText(_ value: Double?) -> String {
        guard sensors.motionAvailable else { return "不可用" }
        guard let value else { return "读取中…" }
        return String(format: "%.1f°", value)
    }

    private var magneticTotalText: String {
        guard let m = sensors.magnetic else { return "读取中…" }
        let total = (m.x * m.x + m.y * m.y + m.z * m.z).squareRoot()
        return String(format: "%.1f µT", total)
    }

    private var pressureText: String {
        guard let pressure = sensors.pressure else { return "读取中…" }
        return String(format: "%.2f kPa", pressure)
    }

    private var altitudeText: String {
        guard let altitude = sensors.relativeAltitude else { return "读取中…" }
        return String(format: "%+.2f 米", altitude)
    }

    private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}
