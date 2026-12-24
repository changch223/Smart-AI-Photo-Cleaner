//
//  PreviewPager.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import AVKit
import Photos

/// 長押しで開く全画面プレビュー（常にダーク）。写真はピンチで拡大、動画は AVKit で再生
struct PreviewPager: View {
    let ids: [String]
    let startID: String
    let isVideo: Bool
    @Binding var selected: Set<String>
    let onClose: () -> Void

    @State private var current: String

    init(ids: [String], startID: String, isVideo: Bool, selected: Binding<Set<String>>, onClose: @escaping () -> Void) {
        self.ids = ids
        self.startID = startID
        self.isVideo = isVideo
        _selected = selected
        self.onClose = onClose
        _current = State(initialValue: startID)
    }

    private var position: Int { (ids.firstIndex(of: current) ?? 0) + 1 }
    private var isSelected: Bool { selected.contains(current) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(ids, id: \.self) { id in
                    Group {
                        if isVideo {
                            VideoPage(id: id, isCurrent: id == current)
                        } else {
                            ZoomablePhoto(id: id)
                        }
                    }
                    .tag(id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            HStack {
                Button(L("close"), action: onClose)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                Spacer()
                Text(L("swipe_position", position, ids.count))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
        }
        .overlay(alignment: .bottom) {
            Button {
                Haptics.selection()
                if isSelected { selected.remove(current) } else { selected.insert(current) }
            } label: {
                CapsuleLabel(text: isSelected ? L("preview_selected") : L("preview_select"),
                             systemImage: isSelected ? "checkmark.circle.fill" : "circle",
                             fill: isSelected ? .danger : Color.white.opacity(0.2))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 20)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - ピンチ拡大

private struct ZoomablePhoto: View {
    let id: String
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        AssetImage(id: id, side: UIScreen.main.bounds.width, fill: false)
            .background(Color.black)
            .scaleEffect(scale)
            .offset(offset)
            .gesture(
                MagnifyGesture()
                    .onChanged { scale = min(5, max(1, baseScale * $0.magnification)) }
                    .onEnded { _ in
                        baseScale = scale
                        if scale <= 1 { reset() }
                    }
            )
            .gesture(
                DragGesture()
                    .onChanged { v in
                        offset = CGSize(width: baseOffset.width + v.translation.width,
                                        height: baseOffset.height + v.translation.height)
                    }
                    .onEnded { _ in baseOffset = offset },
                including: scale > 1 ? .all : .none
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeOut(duration: 0.2)) {
                    if scale > 1 { reset() } else { scale = 2.5; baseScale = 2.5 }
                }
            }
    }

    private func reset() {
        scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero
    }
}

// MARK: - 動画

private struct VideoPage: View {
    let id: String
    let isCurrent: Bool
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: isCurrent) {
            if isCurrent {
                if player == nil { player = await Self.makePlayer(for: id) }
                player?.play()
            } else {
                player?.pause()
            }
        }
        .onDisappear { player?.pause() }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    private static func makePlayer(for id: String) async -> AVPlayer? {
        guard let asset = PhotoImageLoader.shared.asset(for: id) else { return nil }
        let opts = PHVideoRequestOptions()
        opts.isNetworkAccessAllowed = true
        let once = Once()
        let item: AVPlayerItem? = await withCheckedContinuation { cont in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: opts) { item, _ in
                if once.claim() { cont.resume(returning: item) }
            }
        }
        return item.map { AVPlayer(playerItem: $0) }
    }
}
