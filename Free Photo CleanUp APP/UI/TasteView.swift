//
//  TasteView.swift
//  Free Photo CleanUp APP
//
//  AI が覚えた好みを見せる。いつでも最初に戻せる
//

import SwiftUI

extension TasteModel {
    /// 学べた組がまだ少ないうちは決めつけない
    var title: String {
        guard log.count >= 5, !isPaused else { return L("learn_searching") }
        return faceWeight >= 0.55 ? L("learn_face") : faceWeight <= 0.45 ? L("learn_sharp") : L("learn_both")
    }
}

struct TasteView: View {
    @EnvironmentObject private var store: GameStore
    @State private var confirmReset = false

    var body: some View {
        let taste = store.data.taste
        let face = Int((taste.effectiveWeight * 100).rounded())
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(taste.title)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("learn_sharp_share", 100 - face))
                        Spacer()
                        Text(L("learn_face_share", face))
                    }
                    .font(.headline)
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            Color.brand.frame(width: geo.size.width * CGFloat(100 - face) / 100)
                            Color.caution
                        }
                    }
                    .frame(height: 18)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
                    Text(taste.isPaused ? L("learn_paused") : L("learn_count", taste.log.count))
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                .cardSurface(padding: 18)
                Text(L("learn_body"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("learn_reset")) { confirmReset = true }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(taste == TasteModel())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("learn_title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(L("learn_reset_title"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(L("learn_reset"), role: .destructive) { store.resetTaste() }
            Button(L("cancel"), role: .cancel) {}
        }
    }
}
