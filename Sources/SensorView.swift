import SwiftUI
import UIKit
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
    @Published var pressureHistory: [Double] = []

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

        let interval = 0.2 // 约 5Hz，够实时且少重绘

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
                if let self {
                    self.pressureHistory.append(d.pressure.doubleValue)
                    if self.pressureHistory.count > 120 {
                        self.pressureHistory.removeFirst(self.pressureHistory.count - 120)
                    }
                }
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
            ScrollView {
                LazyVStack(spacing: 12) {
                        if sensors.motionAvailable { levelSection }
                        if sensors.accelAvailable { accelSection }
                        if sensors.gyroAvailable { gyroSection }
                        if sensors.motionAvailable { attitudeSection }
                        if sensors.magnetAvailable || sensors.motionAvailable { magneticSection }
                        if sensors.altimeterAvailable { altimeterSection }
                    CompassSection()
                    GPSSection()
                    AmbientLightSection()
                    NoiseSection()
                    StepSection()
                }
                .padding(16)
            }
            .glassPageBackground()
            .navigationTitle("传感器")
        }
        .onAppear { sensors.start() }
        .onDisappear { sensors.stop() }
    }

    private var levelSection: some View {
        GlassSection(title: "气泡水平仪", icon: "level",
                     footer: "把手机平放，气泡居中即水平。") {
            HStack { Spacer(); bubbleLevel; Spacer() }
                .padding(.vertical, 6)
            if let roll = sensors.attitude?.roll {
                GlassRow(icon: "angle", title: "左右倾斜 roll", value: attitudeText(roll), tint: .teal)
            }
            if let pitch = sensors.attitude?.pitch {
                GlassDivider()
                GlassRow(icon: "angle", title: "前后倾斜 pitch", value: attitudeText(pitch), tint: .cyan)
            }
        }
    }

    private var bubbleLevel: some View {
        let diameter: CGFloat = 190
        let bubble: CGFloat = 38
        let maxOffset: CGFloat = (diameter - bubble) / 2 - 6
        let dx = CGFloat(clamp(-sensors.gravity.x, -1, 1)) * maxOffset
        let dy = CGFloat(clamp(sensors.gravity.y, -1, 1)) * maxOffset
        let centered = abs(sensors.gravity.x) < 0.02 && abs(sensors.gravity.y) < 0.02

        return ZStack {
            Circle()
                .fill(Color.primary.opacity(0.04))
            Circle()
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                .frame(width: diameter * 0.55, height: diameter * 0.55)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: diameter, height: 1)
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: diameter)
            Circle()
                .stroke(centered ? Color.green : Color.primary.opacity(0.35), lineWidth: 2)
                .frame(width: bubble + 8, height: bubble + 8)
            // 玻璃气泡
            Circle()
                .fill(centered ? Color.green : Color.blue)
                .frame(width: bubble, height: bubble)
                .offset(x: dx, y: dy)
                .animation(.easeOut(duration: 0.12), value: dx)
                .animation(.easeOut(duration: 0.12), value: dy)
        }
        .frame(width: diameter, height: diameter)
        .background(Color(uiColor: .systemGroupedBackground), in: Circle())
        .overlay(Circle().strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5))
    }

    private var accelSection: some View {
        GlassSection(title: "加速度计（g）", icon: "move.3d") {
            if let a = sensors.accel {
                GlassRow(icon: "move.3d", title: "X", value: fmt(a.x), tint: .red)
                GlassDivider()
                GlassRow(icon: "move.3d", title: "Y", value: fmt(a.y), tint: .green)
                GlassDivider()
                GlassRow(icon: "move.3d", title: "Z", value: fmt(a.z), tint: .blue)
            }
        }
    }

    private var gyroSection: some View {
        GlassSection(title: "陀螺仪（rad/s）", icon: "gyroscope") {
            if let g = sensors.gyro {
                GlassRow(icon: "gyroscope", title: "X", value: fmt(g.x), tint: .red)
                GlassDivider()
                GlassRow(icon: "gyroscope", title: "Y", value: fmt(g.y), tint: .green)
                GlassDivider()
                GlassRow(icon: "gyroscope", title: "Z", value: fmt(g.z), tint: .blue)
            }
        }
    }

    private var attitudeSection: some View {
        GlassSection(title: "设备姿态（度）", icon: "rotate.3d") {
            if let a = sensors.attitude {
                GlassRow(icon: "rotate.3d", title: "横滚 roll", value: attitudeText(a.roll), tint: .purple)
                GlassDivider()
                GlassRow(icon: "rotate.3d", title: "俯仰 pitch", value: attitudeText(a.pitch), tint: .indigo)
                GlassDivider()
                GlassRow(icon: "rotate.3d", title: "偏航 yaw", value: attitudeText(a.yaw), tint: .pink)
            }
        }
    }

    private var magneticSection: some View {
        GlassSection(title: "磁力计（µT）", icon: "magnet",
                     footer: "原始磁场数值，靠近磁铁或电器会明显变化。") {
            if sensors.magnetic != nil {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(magneticTotalText)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("总强度")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            if let m = sensors.magnetic {
                GlassRow(icon: "magnet", title: "X", value: fmt(m.x, digits: 1), tint: .red)
                GlassDivider()
                GlassRow(icon: "magnet", title: "Y", value: fmt(m.y, digits: 1), tint: .green)
                GlassDivider()
                GlassRow(icon: "magnet", title: "Z", value: fmt(m.z, digits: 1), tint: .blue)
                GlassDivider()
                GlassRow(icon: "magnet", title: "总强度", value: magneticTotalText, tint: .orange)
            }
        }
    }

    private var altimeterSection: some View {
        GlassSection(title: "气压计", icon: "gauge.medium",
                     footer: "相对海拔以打开本页时的高度为零点，上下楼梯可看到变化。首次使用需允许「运动与健身」权限。") {
            if sensors.pressure != nil {
                GlassRow(icon: "gauge.medium", title: "气压", value: pressureText, tint: .cyan)
            }
            if sensors.relativeAltitude != nil {
                GlassDivider()
                GlassRow(icon: "mountain.2", title: "相对海拔变化", value: altitudeText, tint: .teal)
            }
            if sensors.pressureHistory.count >= 2 {
                PressureTrendChart(samples: sensors.pressureHistory)
                    .frame(height: 70)
                    .padding(.top, 4)
                Text("气压趋势（本页打开以来）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fmt(_ value: Double, digits: Int = 3) -> String {
        String(format: "%.\(digits)f", value)
    }

    private func attitudeText(_ value: Double) -> String {
        String(format: "%.1f°", value)
    }

    private var magneticTotalText: String {
        guard let m = sensors.magnetic else { return "" }
        let total = (m.x * m.x + m.y * m.y + m.z * m.z).squareRoot()
        return String(format: "%.1f µT", total)
    }

    private var pressureText: String {
        guard let pressure = sensors.pressure else { return "" }
        return String(format: "%.2f kPa", pressure)
    }

    private var altitudeText: String {
        guard let altitude = sensors.relativeAltitude else { return "" }
        return String(format: "%+.2f 米", altitude)
    }

    private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}
