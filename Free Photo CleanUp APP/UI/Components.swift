//
//  Components.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import Photos

// MARK: - 画像

/// PhotoImageLoader から非同期に読み込む正方形ターゲットの画像
struct AssetImage: View {
    let id: String
    var side: CGFloat = 120          // 要求サイズ（pt）
    var fill = true
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        Color.surfaceAlt
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fill ? .fill : .fit)
                }
            }
            .clipped()
            .task(id: id) {
                let px = side * displayScale
                let loaded = await PhotoImageLoader.shared.image(
                    for: id,
                    targetSize: CGSize(width: px, height: px),
                    contentMode: fill ? .aspectFill : .aspectFit)
                if let loaded { image = loaded }
            }
    }
}

// MARK: - ボタン

/// 小さめの破壊的ボタン（ステージングバー用）
struct CompactDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Color.danger, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

// MARK: - カード

struct ResultCard: View {
    let icon: String
    let tint: CardTint
    let title: String
    let subtitle: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint.foreground)
                    .frame(width: 48, height: 48)
                    .background(tint.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .cardSurface()
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - バッジ

struct CornerBadge: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.55, weight: .bold))   // アイコン用（テキストではない）
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
    }
}

/// 「残す」「削除」「ベスト候補」などの小さなカプセル
struct CapsuleLabel: View {
    let text: String
    var systemImage: String?
    var fill: Color
    var foreground: Color = .white

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background(fill, in: Capsule())
    }
}

// MARK: - 進捗オーバーレイ

struct BusyOverlay: View {
    let text: String
    var progress: Double?

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 12) {
                if let progress {
                    ProgressView(value: progress).frame(width: 160)
                } else {
                    ProgressView()
                }
                Text(text).font(.subheadline)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .transition(.opacity)
    }
}

// MARK: - 空状態

struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))                       // 装飾アイコン
                .foregroundStyle(Color.brand)
                .accessibilityHidden(true)
            Text(L("home_none_found"))
                .font(.headline)
                .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
