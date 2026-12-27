//
//  Theme.swift
//  Free Photo CleanUp APP
//

import SwiftUI

extension Color {
    /// `brand` 對應 BrandPrimary。其餘 brandSoft / onBrand / danger / dangerSoft / caution /
    /// cautionSoft / appBackground / surface / surfaceAlt / hairline 由 Xcode 針對同名 colorset
    /// 自動產生的 asset symbols 提供（GeneratedAssetSymbols），不可再手動宣告，否則重複宣告。
    static let brand = Color("BrandPrimary")
}

struct CardSurfaceModifier: ViewModifier {
    var padding: CGFloat
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension View {
    func cardSurface(padding: CGFloat = 14) -> some View {
        modifier(CardSurfaceModifier(padding: padding))
    }
}

private struct ThemedButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let background: Color
    let foreground: Color
    let border: Color?
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                if let border {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(border, lineWidth: 1)
                }
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemedButtonBody(configuration: configuration, background: .brand, foreground: .onBrand, border: nil)
    }
}

struct DestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemedButtonBody(configuration: configuration, background: .danger, foreground: .white, border: nil)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ThemedButtonBody(configuration: configuration, background: .clear, foreground: .brand, border: .hairline)
    }
}

enum ByteFormat {
    static func string(_ bytes: Int64) -> String {
        // 0 のとき英語で "Zero KB" と出るのを避ける
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: bytes)
    }
}
