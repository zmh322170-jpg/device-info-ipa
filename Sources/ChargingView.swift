import SwiftUI

// MARK: - 充电监测仪表盘（界面结构参考 MiniWatts 的仪表盘思路，自行实现）

struct ChargingDashboardView: View {
    @StateObject private var power = ChargingPowerManager()
    @Environment(\.colorScheme) private var colorScheme

    private var info: ChargingPowerInfo? { power.info }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroCard
                if let info, info.inputWatts != nil || info.batteryWatts != nil {
                    splitCard(info)
                }
                if power.history.count >= 2 {
                    chartCard
                }
                metricGrid
                if let sensors = info?.temperatureSensors, !sensors.isEmpty {
                    temperatureList(sensors)
                }
                Text("功率为手机端实测输入；个别机型输入电流传感器只测一路，数值可能偏低。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("充电监测")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            power.start()
        }
        .onDisappear { power.stop() }
    }

    // MARK: 顶部大功率 + 功率环

    private var heroCard: some View {
        let watts = info?.inputWatts
        let scale = gaugeScale(for: watts ?? 0)
        let fraction = watts.map { min(max($0 / scale, 0), 1) } ?? 0
        return VStack(spacing: 14) {
            HStack {
                Label(statusText, systemImage: DeviceInfo.isCharging ? "bolt.fill" : "bolt.slash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                if DeviceInfo.batteryLevelValue >= 0 {
                    Text(DeviceInfo.batteryLevelText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .monospacedDigit()
                }
            }
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 14)
                Circle()
                    .trim(from: CGFloat(0), to: CGFloat(fraction))
                    .stroke(
                        AngularGradient(colors: [.teal, .green, .yellow],
                                        center: .center),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: fraction)
                VStack(spacing: 2) {
                    if let watts {
                        Text(String(format: "%.1f", watts))
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("瓦 W · 充电输入")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                    } else {
                        Image(systemName: "powerplug")
                            .font(.system(size: 34))
                            .foregroundStyle(.white.opacity(0.85))
                        Text(power.attempted ? "未检测到充电输入" : "读取中…")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                        Text("插上充电线后自动显示")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            .frame(width: 210, height: 210)
            .padding(.vertical, 4)
            if let rated = info?.adapterWatts {
                Text("充电头额定 \(String(format: "%.0f", rated)) W")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(red: 0.05, green: 0.16, blue: 0.14),
                           Color(red: 0.03, green: 0.09, blue: 0.13)]
                        : [Color(red: 0.05, green: 0.35, blue: 0.30),
                           Color(red: 0.04, green: 0.20, blue: 0.32)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private var statusText: String {
        switch UIDevice.current.batteryState {
        case .charging: return "充电中"
        case .full: return "已充满"
        case .unplugged: return "未充电"
        default: return "充电监测"
        }
    }

    private func gaugeScale(for watts: Double) -> Double {
        switch watts {
        case ..<15: return 20
        case ..<30: return 40
        case ..<50: return 65
        default: return 100
        }
    }

    // MARK: 输入拆分：进电池 vs 损耗

    private func splitCard(_ info: ChargingPowerInfo) -> some View {
        let input = info.inputWatts
        let cell = info.batteryWatts.map { max($0, 0) }
        let loss: Double? = {
            guard let input, let cell else { return nil }
            return max(input - cell, 0)
        }()
        return card(title: "功率去向", icon: "chart.bar.fill") {
            if let input, let cell, input > 0.1 {
                let cellFraction = min(max(cell / input, 0), 1)
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.green)
                            .frame(width: max(geo.size.width * CGFloat(cellFraction) - 2, 6))
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.orange.opacity(0.85))
                    }
                }
                .frame(height: 16)
                .animation(.easeOut(duration: 0.5), value: cellFraction)
            }
            HStack(spacing: 18) {
                legend(color: .green, label: "进电池",
                       value: cell.map { String(format: "%.1f W", $0) })
                legend(color: .orange, label: "损耗/发热",
                       value: loss.map { String(format: "%.1f W", $0) })
                Spacer()
            }
        }
    }

    private func legend(color: Color, label: String, value: String?) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).font(.caption).foregroundStyle(.secondary)
            if let value {
                Text(value).font(.caption.weight(.semibold)).monospacedDigit()
            }
        }
    }

    // MARK: 实时功率折线

    private var chartCard: some View {
        card(title: "实时功率（近 5 分钟）", icon: "waveform.path.ecg") {
            PowerChart(samples: power.history)
                .frame(height: 130)
            HStack(spacing: 18) {
                legend(color: .green, label: "输入", value: nil)
                legend(color: .teal, label: "进电池", value: nil)
                Spacer()
                if let peak = power.history.compactMap(\.inputWatts).max() {
                    Text("峰值 \(String(format: "%.1f", peak)) W")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: 电压电流温度卡片

    private var metricGrid: some View {
        let items = metricItems
        return Group {
            if !items.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                    GridItem(.flexible(), spacing: 12)],
                          spacing: 12) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(item.title, systemImage: item.icon)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.value)
                                .font(.title3.bold())
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }

    private struct Metric: Identifiable {
        let title: String
        let icon: String
        let value: String
        var id: String { title }
    }

    private var metricItems: [Metric] {
        guard let info else { return [] }
        var items: [Metric] = []
        if let v = info.inputVoltage ?? info.wirelessVoltage {
            items.append(Metric(title: "输入电压", icon: "bolt.horizontal",
                                value: String(format: "%.2f V", v)))
        }
        if let a = info.inputCurrent ?? info.wirelessCurrent {
            items.append(Metric(title: "输入电流", icon: "bolt.horizontal",
                                value: String(format: "%.2f A", a)))
        }
        if let v = info.batteryVoltage {
            items.append(Metric(title: "电池电压", icon: "battery.100",
                                value: String(format: "%.2f V", v)))
        }
        if let a = info.batteryCurrent {
            items.append(Metric(title: "电池电流", icon: "waveform.path.ecg",
                                value: String(format: "%.2f A", a)))
        }
        if let w = info.batteryWatts {
            items.append(Metric(title: "电池功率", icon: "bolt.fill",
                                value: String(format: "%.1f W", w)))
        }
        if let t = info.temperatureC {
            items.append(Metric(title: "电池温度", icon: "thermometer.medium",
                                value: String(format: "%.1f °C", t)))
        }
        if let t = info.chargerTempC {
            items.append(Metric(title: "充电芯片温度", icon: "thermometer.high",
                                value: String(format: "%.1f °C", t)))
        }
        if let t = info.hottestTempC {
            items.append(Metric(title: "最高温度", icon: "flame",
                                value: String(format: "%.1f °C", t)))
        }
        return items
    }

    // MARK: 温度传感器列表

    private func temperatureList(_ sensors: [TempSensorReading]) -> some View {
        card(title: "温度传感器（\(sensors.count) 个）", icon: "thermometer.medium") {
            ForEach(sensors) { sensor in
                HStack(spacing: 10) {
                    Text(sensor.name)
                        .font(.subheadline)
                        .lineLimit(1)
                    if !sensor.key.isEmpty {
                        Text(sensor.key)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12),
                                        in: Capsule())
                    }
                    Spacer()
                    Text(String(format: "%.1f °C", sensor.value))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tempColor(sensor.value))
                        .monospacedDigit()
                }
                .padding(.vertical, 3)
                if sensor.id != sensors.last?.id {
                    Divider()
                }
            }
        }
    }

    private func tempColor(_ value: Double) -> Color {
        switch value {
        case ..<35: return .green
        case ..<45: return .orange
        default: return .red
        }
    }

    // MARK: 通用卡片

    private func card<Content: View>(title: String, icon: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - 自绘功率折线图

struct PowerChart: View {
    let samples: [PowerSample]

    var body: some View {
        GeometryReader { geo in
            let values = samples.flatMap { [$0.inputWatts, $0.batteryWatts] }
                .compactMap { $0 }
            let maxValue = max(values.max() ?? 1, 1) * 1.15
            ZStack {
                // 网格线
                ForEach(0..<4, id: \.self) { i in
                    let y = geo.size.height * CGFloat(i) / 3
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                }
                linePath(keyPath: \.batteryWatts, size: geo.size, maxValue: maxValue)
                    .stroke(Color.teal, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                linePath(keyPath: \.inputWatts, size: geo.size, maxValue: maxValue)
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
        }
    }

    private func linePath(keyPath: KeyPath<PowerSample, Double?>,
                          size: CGSize, maxValue: Double) -> Path {
        Path { path in
            guard samples.count >= 2,
                  let first = samples.first?.date,
                  let last = samples.last?.date else { return }
            let span = max(last.timeIntervalSince(first), 1)
            var started = false
            for sample in samples {
                guard let value = sample[keyPath: keyPath] else {
                    started = false
                    continue
                }
                let x = size.width * CGFloat(sample.date.timeIntervalSince(first) / span)
                let y = size.height
                    - size.height * CGFloat(min(max(value, 0), maxValue) / maxValue)
                if started {
                    path.addLine(to: CGPoint(x: x, y: y))
                } else {
                    path.move(to: CGPoint(x: x, y: y))
                    started = true
                }
            }
        }
    }
}
