// 充电监测仪表盘
//
// 界面组件（Panel / Metric / Pill / BarRow / PowerRing / FlowRow / 配色）
// 适配自开源项目 MiniWatts（https://github.com/ResistanceTo/MiniWatts），
// 布局结构与视觉层级与其 Dashboard 一致，数据层为本 App 的 HID 传感器读取。
//
// Copyright 2026 ZhaoHe Studio
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//     http://www.apache.org/licenses/LICENSE-2.0
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import SwiftUI
import UIKit

// MARK: - 配色（适配自 MiniWatts Theme）

extension Color {
    static func mw(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(red: CGFloat(((traits.userInterfaceStyle == .dark ? dark : light) >> 16) & 0xFF) / 255,
                    green: CGFloat(((traits.userInterfaceStyle == .dark ? dark : light) >> 8) & 0xFF) / 255,
                    blue: CGFloat((traits.userInterfaceStyle == .dark ? dark : light) & 0xFF) / 255,
                    alpha: 1)
        })
    }
    static let mwCanvas = Color.mw(0xEEF1F6, 0x06070A)
    static let mwCanvasTop = Color.mw(0xF7F9FC, 0x0C1018)
    static let mwCard = Color.mw(0xFFFFFF, 0x14171F)
    static let mwCardStroke = Color.mw(0x0A0A0A, 0xFFFFFF).opacity(0.08)
    static let mwAccent = Color.mw(0x0086B3, 0x35DFFF)
    static let mwBattery = Color.mw(0x0E9B57, 0x3FE08C)
    static let mwLoss = Color.mw(0xB86A00, 0xFFB443)
    static let mwDanger = Color.mw(0xC5342B, 0xFF6058)
    static let mwWireless = Color.mw(0x6B4EE6, 0xB49BFF)
    static let mwMuted = Color.mw(0x60687A, 0x8C93A6)

    static func mwTemperature(_ celsius: Double) -> Color {
        switch celsius {
        case ..<28: return Color.mw(0x2C7BE5, 0x4DA3FF)
        case ..<34: return .mwBattery
        case ..<39: return Color.mw(0xB08900, 0xF2D14B)
        case ..<44: return Color.mw(0xB86A00, 0xFFA340)
        default: return .mwDanger
        }
    }
}

enum MWTheme {
    static let cardRadius: CGFloat = 18
    static let cardPadding: CGFloat = 16
    static func gradient(_ color: Color) -> LinearGradient {
        LinearGradient(colors: [color.opacity(0.55), color],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    func mwCaption() -> some View {
        font(.system(size: 11, weight: .semibold, design: .rounded))
            .textCase(.uppercase)
            .tracking(0.9)
            .foregroundStyle(Color.mwMuted)
    }
    func mwReadout(size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .contentTransition(.identity)
    }
    func mwMono(size: CGFloat = 13, weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight, design: .monospaced))
    }
}

// MARK: - 组件（适配自 MiniWatts Backdrop/PowerRing/Dashboard）

struct MWPanel<Content: View>: View {
    var title: String?
    var systemImage: String?
    var trailing: Text?
    @ViewBuilder var content: () -> Content

    init(_ title: String? = nil, systemImage: String? = nil,
         trailing: Text? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || trailing != nil {
                HStack(spacing: 6) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.mwMuted)
                    }
                    if let title { Text(title).mwCaption() }
                    Spacer(minLength: 8)
                    if let trailing {
                        trailing.mwMono(size: 11).foregroundStyle(Color.mwMuted)
                    }
                }
            }
            content()
        }
        .padding(MWTheme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: MWTheme.cardRadius, style: .continuous)
            .fill(Color.mwCard))
        .overlay(RoundedRectangle(cornerRadius: MWTheme.cardRadius, style: .continuous)
            .strokeBorder(Color.mwCardStroke, lineWidth: 1))
    }
}

struct MWMetric: View {
    let caption: String
    let value: String
    var unit: String?
    var tint: Color = .primary
    var footnote: Text?
    var size: CGFloat = 24

    private var isPlaceholder: Bool { value == "—" }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(caption).mwCaption()
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .mwReadout(size: isPlaceholder ? size * 0.7 : size)
                    .foregroundStyle(isPlaceholder ? Color.mwMuted.opacity(0.55) : tint)
                if let unit {
                    Text(unit)
                        .font(.system(size: size * 0.48, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.mwMuted)
                }
            }
            if let footnote {
                footnote.font(.caption2).foregroundStyle(Color.mwMuted).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MWPill: View {
    let text: Text
    var systemImage: String?
    var tint: Color = .mwMuted

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 10, weight: .bold))
            }
            text.font(.system(size: 11, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
    }
}

struct MWBarRow: View {
    let title: Text
    let detail: String
    let fraction: Double
    let tint: Color
    var subtitle: Text?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    title.font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if let subtitle {
                        subtitle.mwMono(size: 10)
                            .foregroundStyle(Color.mwMuted).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(detail).mwReadout(size: 14, weight: .semibold)
                    .foregroundStyle(tint)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.mwMuted.opacity(0.15))
                    Capsule().fill(MWTheme.gradient(tint))
                        .frame(width: max(3, geometry.size.width
                                           * CGFloat(min(max(fraction, 0), 1))))
                }
            }
            .frame(height: 5)
        }
    }
}

/// 280° 双弧表盘：外弧=充电输入，内弧=进电池
struct MWPowerRing: View {
    let inputWatts: Double?
    let batteryWatts: Double?
    let fullScale: Double
    let caption: String?
    var tint: Color = .mwAccent
    var size: CGFloat = 232

    private let sweep: CGFloat = 280.0 / 360.0
    private let startAngle: Double = 130

    private var inputFraction: CGFloat {
        guard fullScale > 0, let inputWatts else { return 0 }
        return CGFloat(min(max(inputWatts / fullScale, 0), 1))
    }
    private var batteryFraction: CGFloat {
        guard fullScale > 0, let batteryWatts, batteryWatts > 0 else { return 0 }
        return CGFloat(min(max(batteryWatts / fullScale, 0), 1))
    }

    var body: some View {
        ZStack {
            ticks
            arc(width: 14, inset: 0, fraction: inputFraction, color: tint)
            arc(width: 8, inset: 26, fraction: batteryFraction, color: .mwBattery)
            centre
        }
        .frame(width: size, height: size)
    }

    private var ticks: some View {
        Canvas { context, canvasSize in
            let centre = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let radius = min(canvasSize.width, canvasSize.height) / 2 - 1
            let count = 57
            for index in 0...count {
                let progress = Double(index) / Double(count)
                let angle = Angle.degrees(startAngle + progress * 280).radians
                let major = index % 7 == 0
                let length: CGFloat = major ? 9 : 5
                let start = CGPoint(x: centre.x + cos(angle) * (radius - length),
                                    y: centre.y + sin(angle) * (radius - length))
                let end = CGPoint(x: centre.x + cos(angle) * radius,
                                  y: centre.y + sin(angle) * radius)
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(path,
                               with: .color(Color.mwMuted.opacity(major ? 0.45 : 0.2)),
                               lineWidth: major ? 1.5 : 1)
            }
        }
    }

    private func arc(width: CGFloat, inset: CGFloat, fraction: CGFloat,
                     color: Color) -> some View {
        ZStack {
            Circle()
                .trim(from: 0, to: sweep)
                .stroke(Color.mwMuted.opacity(0.14),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
            Circle()
                .trim(from: 0, to: sweep * fraction)
                .stroke(MWTheme.gradient(color),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .shadow(color: color.opacity(fraction > 0.01 ? 0.55 : 0), radius: 10)
        }
        .rotationEffect(.degrees(startAngle))
        .padding(width / 2 + inset)
    }

    private var centre: some View {
        VStack(spacing: 2) {
            if let inputWatts {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(String(format: "%.2f", inputWatts))
                        .mwReadout(size: 52)
                        .foregroundStyle(tint)
                    Text(verbatim: "W")
                        .font(.system(size: 20, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.mwMuted)
                }
            } else {
                Text("无读数")
                    .font(.system(size: 22, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.mwMuted.opacity(0.6))
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.mwMuted)
                    .multilineTextAlignment(.center)
            }
            if let batteryWatts, batteryWatts > 0.05 {
                Text("\(String(format: "%.2f", batteryWatts)) W 进电池")
                    .mwMono(size: 11)
                    .foregroundStyle(Color.mwBattery)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 34)
    }
}

struct MWFlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0, rowWidth + spacing + size.width > width {
                totalHeight += rowHeight + spacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += (rowWidth > 0 ? spacing : 0) + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        return CGSize(width: width, height: totalHeight + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct MWPowerFlowBar: View {
    let input: Double
    let toBattery: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geometry in
                let stored = CGFloat(min(toBattery / input, 1))
                HStack(spacing: 2) {
                    Capsule()
                        .fill(MWTheme.gradient(.mwBattery))
                        .frame(width: max(2, geometry.size.width * stored - 1))
                    Capsule()
                        .fill(MWTheme.gradient(.mwLoss).opacity(0.7))
                }
            }
            .frame(height: 8)
            HStack {
                Text("存入电池").font(.caption2).foregroundStyle(Color.mwBattery)
                Spacer()
                Text("系统负载 + 损耗").font(.caption2).foregroundStyle(Color.mwLoss)
            }
        }
    }
}

struct MWLegendDot: View {
    let color: Color
    let text: String
    var dashed: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            LegendLine()
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round,
                                                  dash: dashed ? [3.5, 3.5] : []))
                .frame(width: 16, height: 2.5)
            Text(text).font(.caption2).foregroundStyle(Color.mwMuted)
        }
    }

    private struct LegendLine: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

// MARK: - 充电页（套 MiniWatts 原版多页签：仪表盘 / 温度 / 充电头）
//
// MiniWatts 原版 RootView 是 TabView 多页签（Power / Thermal / Adapter …）。
// 本 App 外层已有五页签，嵌套 TabView 会与外层底部栏冲突，
// 故用自定义底部页签栏实现同样的三页切换效果，内容不再上下滑合并。

struct ChargingDashboardView: View {
    @StateObject private var power = ChargingPowerManager()

    private var info: ChargingPowerInfo? { power.info }
    private var plugged: Bool {
        DeviceInfo.isCharging || info?.externalConnected == true
            || (info?.inputWatts ?? 0) > 0.1
    }
    private var isWireless: Bool {
        info?.inputVoltage == nil && info?.wirelessVoltage != nil
    }
    private var glowColor: Color {
        if ProcessInfo.processInfo.thermalState == .serious
            || ProcessInfo.processInfo.thermalState == .critical { return .mwDanger }
        if isWireless { return .mwWireless }
        return plugged ? .mwAccent : .mwLoss
    }
    private var fullScale: Double {
        guard plugged else { return 15 }
        if info?.inputWatts == nil { return max(info?.adapterWatts ?? 25, 10) }
        return max(info?.adapterWatts ?? 30, 5)
    }

    enum MWTab: String, CaseIterable {
        case dashboard = "仪表盘"
        case thermal = "温度"
        case adapter = "充电头"

        var icon: String {
            switch self {
            case .dashboard: return "bolt.fill"
            case .thermal: return "thermometer.medium"
            case .adapter: return "powerplug.fill"
            }
        }
    }

    @State private var tab: MWTab = .dashboard

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                switch tab {
                case .dashboard:
                    heroPanel
                    batteryPanel
                    breakdownPanel
                    livePanel
                    sessionPanel
                    Text("功率为手机端实测输入；个别机型输入电流传感器只测一路，数值可能偏低。")
                        .font(.caption2)
                        .foregroundStyle(Color.mwMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                case .thermal:
                    if let sensors = info?.temperatureSensors, !sensors.isEmpty {
                        temperaturePanel(sensors)
                    } else {
                        emptyPanel("暂无温度传感器读数")
                    }
                case .adapter:
                    if hasAdapterInfo {
                        adapterPanel
                    } else {
                        emptyPanel("未检测到充电头信息，插上充电线后自动显示")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom) { innerTabBar }
        .background {
            ZStack {
                LinearGradient(colors: [.mwCanvasTop, .mwCanvas],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [glowColor.opacity(0.22), .clear],
                               center: .init(x: 0.5, y: 0.18),
                               startRadius: 0, endRadius: 420)
                    .blendMode(.plusLighter)
            }
            .ignoresSafeArea()
        }
        .navigationTitle(tab.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            power.start()
        }
        .onDisappear { power.stop() }
    }


    private var hasAdapterInfo: Bool {
        guard let info else { return false }
        return info.adapterWatts != nil || !info.pdProfiles.isEmpty
            || info.inputVoltage != nil || info.wirelessVoltage != nil
    }

    private func emptyPanel(_ text: String) -> some View {
        MWPanel {
            HStack(spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(Color.mwMuted)
                Text(text).font(.caption).foregroundStyle(Color.mwMuted)
            }
        }
    }

    /// MiniWatts 原版底部页签的等效实现（自定义栏，避免嵌套 TabView 冲突）
    private var innerTabBar: some View {
        HStack(spacing: 4) {
            ForEach(MWTab.allCases, id: \.self) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { tab = item }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: .semibold))
                        Text(item.rawValue)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(tab == item ? Color.mwAccent : Color.mwMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        Capsule().fill(tab == item
                                       ? Color.mwAccent.opacity(0.16)
                                       : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(Capsule().fill(Color.mwCard))
        .overlay(Capsule().strokeBorder(Color.mwCardStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.10), radius: 12, y: 4)
        .padding(.horizontal, 28)
        .padding(.bottom, 6)
    }

    // MARK: Hero

    private var heroPanel: some View {
        MWPanel {
            VStack(spacing: 14) {
                MWPowerRing(inputWatts: info?.inputWatts,
                            batteryWatts: plugged && info?.inputWatts != nil
                                ? info?.batteryWatts : nil,
                            fullScale: fullScale,
                            caption: plugged ? "充电输入" : "未连接电源",
                            tint: glowColor)
                    .padding(.top, 4)
                MWFlowRow(spacing: 6) {
                    MWPill(text: Text(statusText),
                           systemImage: plugged ? "bolt.fill" : "battery.50",
                           tint: plugged ? .mwAccent : .mwMuted)
                    if isWireless {
                        MWPill(text: Text("无线充电"), systemImage: "wave.3.right",
                               tint: .mwWireless)
                    }
                    if ProcessInfo.processInfo.isLowPowerModeEnabled {
                        MWPill(text: Text("低电量"), systemImage: "battery.25",
                               tint: .mwLoss)
                    }
                    MWPill(text: Text(DeviceInfo.thermalStateText),
                           systemImage: "thermometer.medium",
                           tint: thermalTint)
                }
            }
        }
    }

    private var statusText: String {
        switch UIDevice.current.batteryState {
        case .charging: return "充电中"
        case .full: return "已充满"
        case .unplugged: return "未充电"
        default: return "充电监测"
        }
    }

    private var thermalTint: Color {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .mwBattery
        case .fair: return .mwLoss
        default: return .mwDanger
        }
    }

    // MARK: 电池

    private var batteryPanel: some View {
        MWPanel("电池", systemImage: "battery.100") {
            VStack(spacing: 12) {
                if DeviceInfo.batteryLevelValue >= 0 {
                    let percent = Int((DeviceInfo.batteryLevelValue * 100).rounded())
                    MWBarRow(title: Text("电量"),
                             detail: "\(percent)%",
                             fraction: Double(percent) / 100,
                             tint: percent <= 20 ? .mwDanger : .mwBattery)
                }
                HStack(alignment: .top, spacing: 10) {
                    MWMetric(caption: "电池电压",
                             value: info?.batteryVoltage.map { String(format: "%.2f", $0) } ?? "—",
                             unit: "V", size: 20)
                    MWMetric(caption: "电池电流",
                             value: info?.batteryCurrent.map { String(format: "%.2f", $0) } ?? "—",
                             unit: "A",
                             tint: (info?.batteryCurrent ?? 0) > 0 ? .mwBattery : .primary,
                             size: 20)
                    MWMetric(caption: "电池温度",
                             value: info?.temperatureC.map { String(format: "%.1f", $0) } ?? "—",
                             unit: "°C",
                             tint: info?.temperatureC.map { Color.mwTemperature($0) } ?? .primary,
                             size: 20)
                }
            }
        }
    }

    // MARK: 充电头信息

    @ViewBuilder
    private var adapterPanel: some View {
        if let info, info.adapterWatts != nil || !info.pdProfiles.isEmpty
            || info.inputVoltage != nil || info.wirelessVoltage != nil {
            MWPanel("充电头信息", systemImage: "powerplug",
                    trailing: info.adapterWatts.map { Text("额定 \(String(format: "%.0f", $0)) W") }) {
                VStack(spacing: 12) {
                    if let rated = info.adapterWatts, let input = info.inputWatts, rated > 0 {
                        MWBarRow(title: Text("充电头利用率"),
                                 detail: "\(Int(min(input / rated, 1) * 100))%",
                                 fraction: min(input / rated, 1),
                                 tint: .mwAccent)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        MWMetric(caption: "充电方式",
                                 value: isWireless ? "无线" : "有线",
                                 tint: isWireless ? .mwWireless : .mwAccent, size: 20)
                        MWMetric(caption: "输入电压",
                                 value: (info.inputVoltage ?? info.wirelessVoltage)
                                     .map { String(format: "%.2f", $0) } ?? "—",
                                 unit: "V", size: 20)
                        MWMetric(caption: "输入电流",
                                 value: (info.inputCurrent ?? info.wirelessCurrent)
                                     .map { String(format: "%.2f", $0) } ?? "—",
                                 unit: "A", size: 20)
                    }
                    if !info.pdProfiles.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("USB-PD 协商档位").mwCaption()
                            MWFlowRow(spacing: 6) {
                                ForEach(Array(info.pdProfiles.enumerated()),
                                        id: \.offset) { _, profile in
                                    MWPill(text: Text(String(format: "%.0fV ⎓ %.1fA · %.0fW",
                                                             profile.volts, profile.amps,
                                                             profile.volts * profile.amps)),
                                           tint: .mwAccent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    // MARK: 功率路径

    private var breakdownPanel: some View {
        let input = info?.inputWatts
        let cell = info?.batteryWatts.map { max($0, 0) }
        let loss: Double? = {
            guard let input, let cell else { return nil }
            return max(input - cell, 0)
        }()
        let efficiency: Double? = {
            guard let input, let cell, input > 0.2 else { return nil }
            return min(cell / input * 100, 100)
        }()
        return MWPanel("功率路径", systemImage: "arrow.triangle.branch",
                       trailing: info?.adapterWatts.flatMap { rated in
                           input.map { Text("占额定 \(Int(min($0 / rated, 1) * 100))%") }
                       }) {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    MWMetric(caption: isWireless ? "线圈处" : "手机端口处",
                             value: input.map { String(format: "%.2f", $0) } ?? "—",
                             unit: "W", tint: .mwAccent,
                             footnote: Text(verbatim: isWireless ? "线圈电压 × 电流" : "VQ0u × IQ0u"),
                             size: 22)
                    MWMetric(caption: "进电池",
                             value: cell.map { String(format: "%.2f", $0) } ?? "—",
                             unit: "W", tint: .mwBattery, size: 22)
                }
                HStack(alignment: .top, spacing: 10) {
                    MWMetric(caption: "负载 + 损耗",
                             value: loss.map { String(format: "%.2f", $0) } ?? "—",
                             unit: "W", tint: .mwLoss, size: 22)
                    MWMetric(caption: "进电池占比",
                             value: efficiency.map { String(format: "%.0f", $0) } ?? "—",
                             unit: "%",
                             tint: efficiency.map {
                                 $0 >= 85 ? Color.mwBattery : ($0 >= 70 ? .mwLoss : .mwDanger)
                             } ?? .primary,
                             footnote: Text("进电池功率 ÷ 实测输入"),
                             size: 22)
                }
                if let input, input > 0.2, let cell, cell > 0 {
                    MWPowerFlowBar(input: input, toBattery: cell)
                }
            }
        }
    }

    // MARK: 实时图

    private var livePanel: some View {
        MWPanel("近 5 分钟", systemImage: "waveform.path.ecg",
                trailing: Text("\(power.history.count) 个采样")) {
            VStack(alignment: .leading, spacing: 8) {
                if power.history.count >= 2 {
                    PowerChart(samples: power.history)
                        .frame(height: 130)
                } else {
                    Text("采样中，稍等几秒出现曲线。")
                        .font(.caption)
                        .foregroundStyle(Color.mwMuted)
                        .frame(height: 60)
                }
                HStack(spacing: 14) {
                    MWLegendDot(color: .mwAccent, text: "来自充电头")
                    MWLegendDot(color: .mwBattery, text: "进电池", dashed: true)
                }
            }
        }
    }

    // MARK: 本次充电（按采样积分估算）

    private var sessionPanel: some View {
        let totals = sessionTotals
        return MWPanel("本次充电", systemImage: "sum",
                       trailing: Text(plugged ? "进行中" : "空闲")) {
            if power.history.count >= 2 {
                VStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        MWMetric(caption: "已输入",
                                 value: String(format: "%.2f", totals.inputWh),
                                 unit: "Wh", tint: .mwAccent, size: 20)
                        MWMetric(caption: "已存入",
                                 value: String(format: "%.2f", totals.batteryWh),
                                 unit: "Wh", tint: .mwBattery, size: 20)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        MWMetric(caption: "采样时长",
                                 value: String(format: "%.0f", totals.minutes),
                                 unit: "分钟", size: 20)
                        MWMetric(caption: "进电池占比",
                                 value: totals.inputWh > 0.001
                                     ? String(format: "%.0f", min(totals.batteryWh / totals.inputWh * 100, 100))
                                     : "—",
                                 unit: "%", tint: .mwLoss, size: 20)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "powerplug").foregroundStyle(Color.mwMuted)
                    Text("插上充电线开始计量。电量按实时传感器积分估算，仅统计本页打开期间。")
                        .font(.caption)
                        .foregroundStyle(Color.mwMuted)
                }
            }
        }
    }

    private var sessionTotals: (inputWh: Double, batteryWh: Double, minutes: Double) {
        let samples = power.history
        guard samples.count >= 2 else { return (0, 0, 0) }
        var inputWh = 0.0
        var batteryWh = 0.0
        for i in 1..<samples.count {
            let dt = samples[i].date.timeIntervalSince(samples[i - 1].date) / 3600
            if let w = samples[i].inputWatts { inputWh += w * dt }
            if let w = samples[i].batteryWatts { batteryWh += max(w, 0) * dt }
        }
        let minutes: Double = {
            guard let first = samples.first, let last = samples.last else { return 0 }
            return last.date.timeIntervalSince(first.date) / 60
        }()
        return (inputWh, batteryWh, minutes)
    }

    // MARK: 温度传感器

    private func temperaturePanel(_ sensors: [TempSensorReading]) -> some View {
        MWPanel("温度传感器", systemImage: "thermometer.medium",
                trailing: Text("\(sensors.count) 个")) {
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    MWMetric(caption: "最高",
                             value: info?.hottestTempC.map { String(format: "%.1f", $0) } ?? "—",
                             unit: "°C",
                             tint: info?.hottestTempC.map { Color.mwTemperature($0) } ?? .primary,
                             footnote: info?.hottestTempName.map { Text(verbatim: $0) },
                             size: 20)
                    MWMetric(caption: "电池",
                             value: info?.temperatureC.map { String(format: "%.1f", $0) } ?? "—",
                             unit: "°C",
                             tint: info?.temperatureC.map { Color.mwTemperature($0) } ?? .primary,
                             size: 20)
                    MWMetric(caption: "充电芯片",
                             value: info?.chargerTempC.map { String(format: "%.1f", $0) } ?? "—",
                             unit: "°C",
                             tint: info?.chargerTempC.map { Color.mwTemperature($0) } ?? .primary,
                             size: 20)
                }
                ForEach(sensors) { sensor in
                    MWBarRow(title: Text(verbatim: sensor.key.isEmpty
                                         ? sensor.name : "\(sensor.name) · \(sensor.key)"),
                             detail: String(format: "%.1f °C", sensor.value),
                             fraction: min(max((sensor.value - 15) / 45, 0), 1),
                             tint: Color.mwTemperature(sensor.value))
                }
            }
        }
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
                ForEach(0..<4, id: \.self) { i in
                    let y = geo.size.height * CGFloat(i) / 3
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.mwMuted.opacity(0.15), lineWidth: 1)
                }
                linePath(keyPath: \.batteryWatts, size: geo.size, maxValue: maxValue)
                    .stroke(Color.mwBattery,
                            style: StrokeStyle(lineWidth: 2, lineJoin: .round,
                                               dash: [4, 4]))
                linePath(keyPath: \.inputWatts, size: geo.size, maxValue: maxValue)
                    .stroke(Color.mwAccent,
                            style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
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
