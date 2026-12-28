import SwiftUI
import UIKit

// MARK: - v3.0 设计系统
//
// 学成熟同类 App 的结构手法（系统设置/健康类层级、MiniWatts 仪表结构、
// Lirum 类工具分组），不抄素材：
// - 内容层素色：grouped 背景 + 白/深灰卡片，细边框，无彩色光晕、无满屏玻璃；
// - 玻璃只在控件层：底部页签（系统自动）、按钮 .glass/.glassProminent、
//   充电页内层页签胶囊；
// - 每页一个重点：英雄卡大数字 + 环/条，其余进分组卡；
// - 行：30pt 图标色块（语义色 14% 底）+ 左标签 + 右值，数值等宽对齐；
// - 字体：标题 semibold、数字 rounded + monospacedDigit、说明 caption 次级色；
// - 间距：页面边距 16、卡间距 14、卡内边距 16、行高 ≥36、圆角卡 20/小块 14。

enum DS {
    static let pagePadding: CGFloat = 16
    static let cardSpacing: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let cardRadius: CGFloat = 20
    static let tileRadius: CGFloat = 14
    static let accent = Color.blue

    static var cardFill: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static var tileFill: Color { Color(uiColor: .tertiarySystemGroupedBackground) }
    static var stroke: Color { Color(uiColor: .separator).opacity(0.45) }
    static var track: Color { Color.primary.opacity(0.09) }
}

/// 页面背景：干净素色（系统 grouped），深浅色自动适配
struct GlassBackground: View {
    var body: some View {
        Color(uiColor: .systemGroupedBackground)
            .ignoresSafeArea()
    }
}

extension View {
    /// 素色卡片。tint 参数保留兼容旧调用，现忽略（卡片一律素色）。
    func glassCard(cornerRadius: CGFloat = DS.cardRadius, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(DS.cardFill, in: shape)
            .overlay(shape.strokeBorder(DS.stroke, lineWidth: 0.5))
    }

    func glassPageBackground() -> some View {
        self.background { GlassBackground() }
    }

    /// 数字大字：rounded + 等宽数字，刷新时不跳动
    func dsNumber(size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
    }
}

/// 图标色块：语义色平涂 + 白色字形（系统设置式 29pt）
struct IconTile: View {
    let icon: String
    var tint: Color = .blue
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint,
                        in: RoundedRectangle(cornerRadius: size * 0.28,
                                             style: .continuous))
    }
}

/// 状态胶囊：小圆点/图标 + 短文本
struct StatusPill: View {
    let text: String
    var icon: String? = nil
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
            }
            Text(text)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(tint.opacity(0.13), in: Capsule())
    }
}

/// 带标题的分组卡：图标色块 + 标题 + 内容 + 可选脚注
struct GlassSection<Content: View>: View {
    let title: String
    var icon: String? = nil
    var tint: Color = .blue
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                if let icon {
                    IconTile(icon: icon, tint: tint, size: 28)
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
            }
            content()
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.cardPadding)
        .glassCard()
    }
}

/// 行：图标色块 + 标签贴左 + 值贴右，整齐对齐
struct GlassRow: View {
    let icon: String
    let title: String
    let value: String
    var tint: Color = .blue

    var body: some View {
        HStack(spacing: 11) {
            IconTile(icon: icon, tint: tint)
            Text(title)
                .font(.system(size: 15))
                .lineLimit(2)
            Spacer(minLength: 10)
            Text(value)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 36)
    }
}

/// 分隔线：与标签左边缘对齐（图标块 30 + 间距 11）
struct GlassDivider: View {
    var body: some View {
        Rectangle()
            .fill(DS.stroke)
            .frame(height: 0.5)
            .padding(.leading, 41)
    }
}

/// 指标小块：小标签在上、大数字在下（两列网格用）
struct MetricTile: View {
    let icon: String
    let label: String
    let value: String
    var detail: String? = nil
    var tint: Color = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .dsNumber(size: 21)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(DS.tileFill,
                    in: RoundedRectangle(cornerRadius: DS.tileRadius,
                                         style: .continuous))
    }
}

/// 三轴小块：X/Y/Z 并排，轴名带语义色
struct AxisTile: View {
    let axis: String
    let value: String
    var tint: Color = .blue

    var body: some View {
        VStack(spacing: 3) {
            Text(axis)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
            Text(value)
                .dsNumber(size: 16)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(DS.tileFill,
                    in: RoundedRectangle(cornerRadius: DS.tileRadius,
                                         style: .continuous))
    }
}

/// 精致进度条：胶囊轨道 + 语义色填充，带标签与右侧数值
struct BarGauge: View {
    let label: String
    let valueText: String
    let fraction: Double
    var tint: Color = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 15))
                Spacer(minLength: 10)
                Text(valueText)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.track)
                    Capsule().fill(tint)
                        .frame(width: max(6, geo.size.width
                                           * CGFloat(min(max(fraction, 0), 1))))
                }
            }
            .frame(height: 7)
            .animation(.easeInOut(duration: 0.35), value: fraction)
        }
        .padding(.vertical, 2)
    }
}

/// 环形仪表：轨道 + 圆头弧 + 中心大数字
struct RingGauge: View {
    let fraction: Double
    let centerText: String
    var caption: String? = nil
    var icon: String? = nil
    var tint: Color = .blue
    var size: CGFloat = 104
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(fraction, 0), 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth,
                                                  lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: fraction)
            VStack(spacing: 1) {
                Text(centerText)
                    .dsNumber(size: size * 0.24, weight: .bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let caption {
                    Text(caption)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
            .padding(.horizontal, lineWidth + 4)
        }
        .frame(width: size, height: size)
    }
}
