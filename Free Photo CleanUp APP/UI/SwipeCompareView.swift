//
//  SwipeCompareView.swift
//  Free Photo CleanUp APP
//

import SwiftUI

/// 1 枚ずつ比べる（常にダーク）。右 = 残す、左 = 削除
struct SwipeCompareView: View {
    let ids: [String]
    let initialKeep: Set<String>
    let bestID: String?
    /// 2 つ目の引数: すべて「削除」にしたため、おすすめの 1 枚を自動で残した
    let onFinish: (Set<String>, Bool) -> Void
    let onCancel: () -> Void

    private static let hintKey = "SwipeCompare.hintShown"
    private static let commitDistance: CGFloat = 90

    @State private var index = 0
    @State private var decisions: [String: Bool] = [:]   // true = 残す
    @State private var drag: CGSize = .zero
    @State private var isFlying = false
    @State private var didFinish = false
    @State private var compareHeld = false
    @State private var showHint = !UserDefaults.standard.bool(forKey: SwipeCompareView.hintKey)

    private var currentID: String? { ids[safe: index] }
    private var nextID: String? { ids[safe: index + 1] }
    private var canCompare: Bool { currentID != nil && bestID != nil && currentID != bestID }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                topBar
                segments
                cardArea
                if showHint {
                    Text(L("swipe_hint"))
                        .font(.footnote)
                        .foregroundStyle(Color.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .transition(.opacity)
                }
                controls
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }

    // MARK: Top

    private var topBar: some View {
        HStack {
            Button(L("close"), action: onCancel)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            Spacer()
            Text(L("swipe_position", min(index + 1, ids.count), ids.count))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Spacer()
            Button(L("done")) { finish() }
                .fontWeight(.semibold)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
        }
        .font(.body)
        .foregroundStyle(Color.white)
    }

    private var segments: some View {
        HStack(spacing: 4) {
            ForEach(ids, id: \.self) { id in
                Capsule()
                    .fill(color(for: decisions[id]))
                    .frame(height: 4)
            }
        }
        .accessibilityHidden(true)
    }

    private func color(for decision: Bool?) -> Color {
        switch decision {
        case .some(true): return .brand
        case .some(false): return .danger
        case .none: return Color.white.opacity(0.25)
        }
    }

    // MARK: Card

    private var cardArea: some View {
        GeometryReader { geo in
            ZStack {
                if let nextID {
                    photoCard(nextID, size: geo.size)
                        .scaleEffect(0.95 + 0.05 * min(1, abs(drag.width) / Self.commitDistance))
                        .id(nextID)
                }
                if let currentID {
                    photoCard(currentID, size: geo.size)
                        .overlay { stamps }
                        .overlay { compareOverlay(size: geo.size) }
                        .offset(x: drag.width, y: drag.height * 0.3)
                        .rotationEffect(.degrees(Double(drag.width / 18)))
                        .gesture(dragGesture)
                        .id(currentID)
                        .accessibilityLabel(AssetMeta.dateString(currentID))
                        .accessibilityAction(named: L("review_keep")) { commit(keep: true) }
                        .accessibilityAction(named: L("review_delete_state")) { commit(keep: false) }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func photoCard(_ id: String, size: CGSize) -> some View {
        AssetImage(id: id, side: max(size.width, size.height), fill: false)
            .frame(width: size.width, height: size.height)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var stamps: some View {
        ZStack {
            VStack {
                HStack {
                    stamp(L("review_keep"), color: .brand)
                        .opacity(Double(min(1, max(0, drag.width) / Self.commitDistance)))
                        .rotationEffect(.degrees(-12))
                    Spacer()
                }
                Spacer()
            }
            VStack {
                HStack {
                    Spacer()
                    stamp(L("swipe_stamp_delete"), color: .danger)
                        .opacity(Double(min(1, max(0, -drag.width) / Self.commitDistance)))
                        .rotationEffect(.degrees(12))
                }
                Spacer()
            }
        }
        .padding(20)
        .allowsHitTesting(false)
    }

    private func stamp(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color, lineWidth: 3))
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func compareOverlay(size: CGSize) -> some View {
        if compareHeld, let bestID {
            AssetImage(id: bestID, side: max(size.width, size.height), fill: false)
                .frame(width: size.width, height: size.height)
                .background(Color.black)
                .overlay(alignment: .topLeading) {
                    CapsuleLabel(text: L("review_best_badge"), systemImage: "star.fill", fill: .brand, foreground: .onBrand)
                        .padding(14)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .allowsHitTesting(false)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard !isFlying else { return }
                drag = value.translation
            }
            .onEnded { value in
                guard !isFlying else { return }
                if value.translation.width > Self.commitDistance {
                    commit(keep: true)
                } else if value.translation.width < -Self.commitDistance {
                    commit(keep: false)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }
                }
            }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 0) {
            roundControl(L("swipe_undo"), icon: "arrow.uturn.backward", color: .white, enabled: index > 0) { undo() }
            roundControl(L("swipe_stamp_delete"), icon: "xmark", color: .danger, enabled: currentID != nil) { commit(keep: false) }
            roundControl(L("review_keep"), icon: "checkmark", color: .brand, enabled: currentID != nil) { commit(keep: true) }
            compareControl
        }
    }

    private func roundControl(_ title: String, icon: String, color: Color, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 56, height: 56)
                    .background(Color.white.opacity(0.12), in: Circle())
                Text(title)
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private var compareControl: some View {
        VStack(spacing: 6) {
            Image(systemName: "eye")
                .font(.title3.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(compareHeld ? 0.3 : 0.12), in: Circle())
            Text(L("swipe_compare"))
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .opacity(canCompare ? 1 : 0.35)
        .onLongPressGesture(minimumDuration: 0, maximumDistance: 60, pressing: { pressing in
            compareHeld = pressing && canCompare
        }, perform: {})
        .allowsHitTesting(canCompare)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("swipe_compare"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { compareHeld.toggle() }
    }

    // MARK: Logic

    private func commit(keep: Bool) {
        guard !isFlying, let id = currentID else { return }
        isFlying = true
        Haptics.impact()
        if showHint {
            UserDefaults.standard.set(true, forKey: Self.hintKey)
            withAnimation { showHint = false }
        }
        withAnimation(.easeIn(duration: 0.22)) {
            drag = CGSize(width: keep ? 700 : -700, height: drag.height)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 230_000_000)
            decisions[id] = keep
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                drag = .zero
                index += 1
            }
            isFlying = false
            if index >= ids.count { finish() }
        }
    }

    private func undo() {
        guard !isFlying, index > 0 else { return }
        Haptics.selection()
        index -= 1
        decisions[ids[index]] = nil
    }

    private func finish() {
        guard !didFinish else { return }   // onFinish は 1 回だけ
        didFinish = true
        var keep = Set<String>()
        for id in ids {
            if let d = decisions[id] {
                if d { keep.insert(id) }
            } else if initialKeep.contains(id) {
                keep.insert(id)
            }
        }
        var forced = false
        if keep.isEmpty, let fallback = bestID ?? ids.first {
            keep = [fallback]
            forced = true
        }
        onFinish(keep, forced)
    }
}
