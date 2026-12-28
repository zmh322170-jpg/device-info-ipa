import SwiftUI
import UIKit
import CoreMotion

// MARK: - 气压计（传感器页只保留真能看的项目）

final class SensorManager: ObservableObject {
    @Published var pressure: Double?
    @Published var relativeAltitude: Double?
    @Published var pressureHistory: [Double] = []
    @Published var altimeterAvailable = true

    private let altimeter = CMAltimeter()
    private var running = false
    private var lastPublish = Date.distantPast

    func start() {
        guard !running else { return }
        running = true
        altimeterAvailable = CMAltimeter.isRelativeAltitudeAvailable()
        guard altimeterAvailable else { return }
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let now = Date()
            guard now.timeIntervalSince(self.lastPublish) >= 1 else { return }
            self.lastPublish = now
            let value = data.pressure.doubleValue
            if self.pressure == nil || abs((self.pressure ?? 0) - value) >= 0.01 {
                self.pressure = value
            }
            let altitude = data.relativeAltitude.doubleValue
            if self.relativeAltitude == nil
                || abs((self.relativeAltitude ?? 0) - altitude) >= 0.05 {
                self.relativeAltitude = altitude
            }
            self.pressureHistory.append(value)
            if self.pressureHistory.count > 60 {
                self.pressureHistory.removeFirst(self.pressureHistory.count - 60)
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        altimeter.stopRelativeAltitudeUpdates()
    }
}

struct SensorView: View {
    @StateObject private var sensors = SensorManager()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    CompassSection()
                    if sensors.altimeterAvailable, sensors.pressure != nil {
                        altimeterSection
                    }
                    AmbientLightSection()
                    StepSection()
                    GPSSection()
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
            }
            .glassPageBackground()
            .navigationTitle("传感器")
        }
        .onAppear { sensors.start() }
        .onDisappear { sensors.stop() }
    }

    private var altimeterSection: some View {
        GlassSection(title: "气压计", icon: "gauge.medium", tint: .cyan,
                     footer: "相对海拔以打开本页时的高度为零点，上下楼梯可看到变化。首次使用需允许「运动与健身」权限。") {
            HStack(spacing: 10) {
                MetricTile(icon: "gauge.medium", label: "气压",
                           value: pressureText, tint: .cyan)
                if sensors.relativeAltitude != nil {
                    MetricTile(icon: "mountain.2", label: "相对海拔变化",
                               value: altitudeText, tint: .teal)
                }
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

    private var pressureText: String {
        guard let pressure = sensors.pressure else { return "" }
        return String(format: "%.2f kPa", pressure)
    }

    private var altitudeText: String {
        guard let altitude = sensors.relativeAltitude else { return "" }
        return String(format: "%+.2f 米", altitude)
    }
}
