//
//  CompletionView.swift
//  Free Photo CleanUp APP
//

import SwiftUI

struct CompletionView: View {
    let count: Int
    let bytes: Int64
    let kind: CleanupKind

    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var router: Router
    @State private var appeared = false

    private var nextKind: CleanupKind? {
        CleanupKind.allCases.first { $0 != kind && engine.summary(for: $0).count > 0 }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(Color.brandSoft)
                    CheckShape()
                        .trim(from: 0, to: appeared ? 1 : 0)
                        .stroke(Color.brand, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                        .padding(34)
                }
                .frame(width: 110, height: 110)
                .scaleEffect(appeared ? 1 : 0.6)
                .opacity(appeared ? 1 : 0)
                .padding(.top, 24)
                .accessibilityHidden(true)

                Text(L("done_freed_label"))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                Text(ByteFormat.string(bytes))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.brand)
                Text(L("done_moved", count))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 6) {
                    Text(L("done_tip_title"))
                        .font(.headline)
                    Text(L("done_tip_body"))
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(padding: 16)

                if let next = nextKind {
                    ResultCard(icon: next.icon, tint: next.tint, title: next.title,
                               subtitle: engine.subtitle(for: next)) {
                        router.replace(with: next.route)
                    }
                }

                Button(L("done_home")) {
                    // 星をお願いした直後に、全画面の広告を続けて出さない
                    guard !ReviewPrompt.askedJustNow else { router.popToRoot(); return }
                    InterstitialAdManager.shared.showAfterCleanupIfEligible(
                        from: UIApplication.shared.topMostVisibleViewController()
                    ) { router.popToRoot() }
                }
                .buttonStyle(GhostButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Color.appBackground)
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            Haptics.success()
            Analytics.log("completion_shown", ["kind": kind.rawValue, "count": count])
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
        }
        .asksForReview(count > 0 ? .cleanup : nil, after: 1.2)
    }
}

private struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.08))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.1))
        return p
    }
}
