import SwiftUI

// MARK: - Liquid Glass 设计系统（iOS 26 原生玻璃材质）
//
// 参考液态玻璃设计语言：半透明悬浮、边缘高光、背景色彩透过玻璃折射。
// 背景用 MeshGradient 彩色光晕衬托，卡片/按钮用系统 .glassEffect()。

/// 彩色光晕背景：让玻璃卡片有东西可折射，深浅模式各一套配色。
struct GlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                    [0.0, 0.5], [0.5, 0.5], [1.0, 0.5],
                    [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
                ],
                colors: colorScheme == .dark ? darkColors : lightColors
            )
            // 漂浮光晕，增强折射层次
            Circle()
                .fill(Color.teal.opacity(colorScheme == .dark ? 0.35 : 0.30))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -130, y: -260)
            Circle()
                .fill(Color.indigo.opacity(colorScheme == .dark ? 0.35 : 0.25))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 140, y: 40)
            Circle()
                .fill(Color.pink.opacity(colorScheme == .dark ? 0.22 : 0.18))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: -90, y: 320)
        }
        .ignoresSafeArea()
    }

    private var darkColors: [Color] {
        [
            Color(red: 0.02, green: 0.10, blue: 0.14),
            Color(red: 0.03, green: 0.16, blue: 0.20),
            Color(red: 0.08, green: 0.08, blue: 0.22),
            Color(red: 0.02, green: 0.14, blue: 0.16),
            Color(red: 0.04, green: 0.10, blue: 0.18),
            Color(red: 0.12, green: 0.06, blue: 0.20),
            Color(red: 0.03, green: 0.08, blue: 0.12),
            Color(red: 0.05, green: 0.10, blue: 0.16),
            Color(red: 0.02, green: 0.06, blue: 0.10),
        ]
    }

    private var lightColors: [Color] {
        [
            Color(red: 0.75, green: 0.95, blue: 0.92),
            Color(red: 0.72, green: 0.88, blue: 0.98),
            Color(red: 0.85, green: 0.82, blue: 0.98),
            Color(red: 0.80, green: 0.96, blue: 0.88),
            Color(red: 0.88, green: 0.93, blue: 0.99),
            Color(red: 0.95, green: 0.85, blue: 0.95),
            Color(red: 0.82, green: 0.92, blue: 0.97),
            Color(red: 0.90, green: 0.95, blue: 0.92),
            Color(red: 0.86, green: 0.90, blue: 0.98),
        ]
    }
}

extension View {
    /// 玻璃卡片：圆角玻璃材质 + 高光描边（系统玻璃自带边缘高光，再叠一层细描边强化）
    func glassCard(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        let glass: Glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
        return self
            .glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.45), .white.opacity(0.05), .white.opacity(0.20)],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
    }

    /// 页面统一背景
    func glassPageBackground() -> some View {
        self.background { GlassBackground() }
    }
}

/// 带标题的玻璃分组卡片
struct GlassSection<Content: View>: View {
    let title: String
    var icon: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let icon {
                Label(title, systemImage: icon)
                    .font(.headline)
            } else {
                Text(title)
                    .font(.headline)
            }
            content()
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard()
    }
}

/// 玻璃行：渐变图标徽章 + 标题 + 等宽数值
struct GlassRow: View {
    let icon: String
    let title: String
    let value: String
    var tint: Color = .teal

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(
                    LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
            Text(title)
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 3)
    }
}

/// 分隔线（玻璃上用半透明）
struct GlassDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 44)
    }
}
