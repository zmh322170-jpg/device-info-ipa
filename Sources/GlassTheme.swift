import SwiftUI
import UIKit

// MARK: - 界面主题（素色面板 + 玻璃只用在控件）
//
// 规矩（参考 liquidglass.onemorethink.dev/docs/layout）：
// 玻璃只用在控件（按钮/页签），大面板用普通素色；
// 间距统一：控件间 8、行间 12、面板内边距 16、面板间 12；
// 标签贴左边缘、值贴右边缘。素色面板也避免满屏 glassEffect 拖慢滑动。

/// 页面背景：干净素色，浅色近白灰、深色近黑（系统 grouped 背景）
struct GlassBackground: View {
    var body: some View {
        Color(uiColor: .systemGroupedBackground)
            .ignoresSafeArea()
    }
}

extension View {
    /// 素色面板：secondarySystemGroupedBackground + 细边框，无玻璃、无阴影、无模糊。
    /// tint 参数保留兼容旧调用，现忽略（面板一律素色）。
    func glassCard(cornerRadius: CGFloat = 18, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay(shape.strokeBorder(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5))
    }

    /// 页面统一背景
    func glassPageBackground() -> some View {
        self.background { GlassBackground() }
    }
}

/// 带标题的素色分组面板
struct GlassSection<Content: View>: View {
    let title: String
    var icon: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let icon {
                Label(title, systemImage: icon)
                    .font(.headline)
                    .foregroundStyle(.primary)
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
        .padding(16)
        .glassCard()
    }
}

/// 行：单色小图标 + 标签贴左 + 值贴右。tint 保留兼容旧调用，现统一单色。
struct GlassRow: View {
    let icon: String
    let title: String
    let value: String
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 24)
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 28)
    }
}

/// 分隔线
struct GlassDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .separator).opacity(0.5))
            .frame(height: 0.5)
            .padding(.leading, 36)
    }
}
