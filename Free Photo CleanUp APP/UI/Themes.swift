//
//  Themes.swift
//  Free Photo CleanUp APP
//
//  着せ替え：ベストアルバムの表紙、結果カード、年間カレンダーの柄
//

import SwiftUI

enum CardTheme: String, CaseIterable, Identifiable {
    case standard, sea, sunset, party

    static let storageKey = "cardTheme"
    var id: String { rawValue }
    var isFree: Bool { self == .standard }
    var title: String { L("theme_\(rawValue)") }

    private func rgb(_ h: UInt32) -> Color {
        Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
    }

    var background: Color {
        switch self {
        case .standard: return rgb(0x087F70)
        case .sea: return rgb(0x0B5F7A)
        case .sunset: return rgb(0xF79A78)
        case .party: return rgb(0x4F54A3)
        }
    }

    var foreground: Color { self == .sunset ? rgb(0x2A120A) : .white }

    /// 購入していない柄が保存されていたら（返金など）、標準に戻す
    static func current(stored: String, owned: Bool) -> CardTheme {
        let t = CardTheme(rawValue: stored) ?? .standard
        return t.isFree || owned ? t : .standard
    }

    @MainActor static var current: CardTheme {
        current(stored: UserDefaults.standard.string(forKey: storageKey) ?? "", owned: PurchaseManager.shared.ownsThemes)
    }

    fileprivate func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        switch self {
        case .standard:
            break
        case .sea:
            for (i, c) in [0x0F7591, 0x138AA8].enumerated() {
                let y = size.height - CGFloat(34 - i * 16)
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height))
                p.addLine(to: CGPoint(x: 0, y: y))
                var x: CGFloat = i == 0 ? 0 : -20
                while x < size.width {
                    p.addQuadCurve(to: CGPoint(x: x + 40, y: y), control: CGPoint(x: x + 20, y: y - 14))
                    x += 40
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(rgb(UInt32(c))))
            }
        case .sunset:
            let r: CGFloat = 46
            ctx.fill(Path(ellipseIn: CGRect(x: size.width - r * 1.7, y: -r * 0.3, width: r * 2, height: r * 2)), with: .color(rgb(0xFFD58A)))
            ctx.fill(Path(CGRect(x: 0, y: size.height - 12, width: size.width, height: 12)), with: .color(rgb(0xE9785A)))
        case .party:
            var x: CGFloat = 0
            var i = 0
            while x < size.width {
                var p = Path()
                p.addLines([CGPoint(x: x + 3, y: 0), CGPoint(x: x + 25, y: 0), CGPoint(x: x + 14, y: 18)])
                p.closeSubpath()
                ctx.fill(p, with: .color(rgb([0xFFCF4A, 0xFF7D7D, 0x7FE0CF][i % 3])))
                x += 28
                i += 1
            }
        }
    }
}

struct ThemeBackground: View {
    let theme: CardTheme
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(theme.background))
            theme.draw(ctx, size)
        }
        .accessibilityHidden(true)
    }
}

/// 柄に重ならないよう、余白をとったカード
struct ThemedCard: ViewModifier {
    let theme: CardTheme
    var radius: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .foregroundStyle(theme.foreground)
            .padding(.horizontal, 18)
            .padding(.top, theme == .party ? 32 : 18)
            .padding(.bottom, theme == .sea ? 44 : theme == .sunset ? 26 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ThemeBackground(theme: theme) }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct ThemesView: View {
    @EnvironmentObject private var purchase: PurchaseManager
    @AppStorage(CardTheme.storageKey) private var stored = ""
    #if DEBUG
    /// 撮影用: `-themePreview sea` で、選んだ状態から始める
    @State private var preview = CardTheme(rawValue: UserDefaults.standard.string(forKey: "themePreview") ?? "")
    #else
    @State private var preview: CardTheme?
    #endif

    private var inUse: CardTheme { CardTheme.current(stored: stored, owned: purchase.ownsThemes) }

    var body: some View {
        let shown = preview ?? inUse
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("album_title")).font(.system(.title, design: .rounded).weight(.bold))
                    HStack(spacing: 8) {
                        CatIllustration().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        CatIllustration(awake: false).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .frame(height: 130)
                    Text(L("themes_preview_note")).font(.subheadline)
                }
                .modifier(ThemedCard(theme: shown))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                    ForEach(CardTheme.allCases) { swatch($0, selected: shown == $0) }
                }

                if shown.isFree || purchase.ownsThemes {
                    Button(shown == inUse ? L("themes_in_use") : L("themes_use")) {
                        Haptics.success()
                        stored = shown.rawValue
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(shown == inUse)
                } else {
                    if let product = purchase.themesProduct {
                        Button(L("themes_buy", product.displayPrice)) {
                            Task { if await purchase.purchase(PurchaseManager.themesProductID) { stored = shown.rawValue } }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(purchase.isWorking)
                    } else {
                        Button(L("settings_unavailable")) {}
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(true)
                    }
                    Text(L("themes_buy_note"))
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !purchase.ownsThemes {
                    Button(L("settings_restore")) { Task { await purchase.restore() } }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(purchase.isWorking)
                }
                if purchase.isWorking { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("themes_title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if purchase.themesProduct == nil, !purchase.ownsThemes { await purchase.loadProduct() } }
    }

    private func swatch(_ t: CardTheme, selected: Bool) -> some View {
        let locked = !t.isFree && !purchase.ownsThemes
        return Button {
            Haptics.selection()
            preview = t
        } label: {
            HStack {
                Text(t.title).font(.headline)
                Spacer()
                if locked { Image(systemName: "lock.fill").font(.footnote) }
            }
            .foregroundStyle(t.foreground)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background { ThemeBackground(theme: t) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary, lineWidth: 3) }
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityValue(locked ? L("themes_locked") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
