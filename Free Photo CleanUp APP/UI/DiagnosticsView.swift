//
//  DiagnosticsView.swift
//  Free Photo CleanUp APP
//
//  実機テスト用の診断画面。DEBUG ビルドにのみ含まれる（Release には存在しない）。
//

#if DEBUG
import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var purchase: PurchaseManager
    @EnvironmentObject private var router: Router

    @State private var resetMessage: String?

    var body: some View {
        List {
            summarySection
            toolsSection
            actionsSection
        }
        .navigationTitle(Text(verbatim: "診断"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Summary

    private var summarySection: some View {
        Section(header: Text(verbatim: "サマリー")) {
            row("フェーズ", phaseText)
            row("ライブラリ / スキャン済み", "\(engine.libraryCount) / \(engine.scannedCount)")
            row("類似グループ", "\(engine.similarGroups.count)")
            row("ぼやけ", "\(engine.blurry.count)")
            row("スクリーンショット", "\(engine.screenshots.count) (\(ByteFormat.string(engine.summary(for: .screenshots).bytes)))")
            row("大きい動画", "\(engine.largeVideos.count)")
            row("インデックスファイル", ByteFormat.string(LibraryIndexStore.fileSize()))
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                row("メモリ (phys_footprint)", String(format: "%.0f MB", Log.memoryFootprintMB()))
            }
            if let last = engine.lastRun {
                row("直近の実行", String(format: "%.1f 秒 / %d 枚 / %.1f 枚/秒%@", last.duration, last.processed,
                                      last.photosPerSecond, last.cancelled ? "（中断）" : ""))
            } else {
                row("直近の実行", "-")
            }
            row("サムネイル失敗（累計）", "\(engine.thumbnailFailures)")
            row("起動回数", "\(CleanupStats.launchCount)")
            row("広告なし", purchase.isAdFree ? "ON" : "OFF")
        }
    }

    private var phaseText: String {
        switch engine.phase {
        case .idle: return "idle"
        case .scanning: return "scanning (\(engine.runProcessed)/\(engine.runTotal))"
        case .finished: return "finished"
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value).monospacedDigit().multilineTextAlignment(.trailing)
        } label: {
            Text(verbatim: title)
        }
    }

    // MARK: Tools

    private var toolsSection: some View {
        Section(header: Text(verbatim: "ツール")) {
            NavigationLink { DiagnosticsLogView() } label: { Text(verbatim: "ライブログ") }
            NavigationLink { BlurInspectorView() } label: { Text(verbatim: "ぼやけインスペクタ") }
        }
    }

    // MARK: Actions

    private var actionsSection: some View {
        Section(header: Text(verbatim: "アクション"), footer: resetMessage.map { Text(verbatim: $0) }) {
            Button { 
                Log.ui("diagnostics: rescan from scratch")
                engine.rescanAll()
                router.popToRoot()
            } label: { Text(verbatim: "インデックスを消して再スキャン") }
            Button {
                AppOpenAdManager.resetThrottle()
                InterstitialAdManager.shared.resetThrottle()
                resetMessage = "広告の間隔制限をリセットしました"
            } label: { Text(verbatim: "広告の間隔制限をリセット") }
            Button {
                ReviewPrompt.resetRecord()
                resetMessage = "レビュー依頼の記録をリセットしました"
            } label: { Text(verbatim: "レビュー依頼の記録をリセット") }
        }
    }
}

// MARK: - ライブログ

struct DiagnosticsLogView: View {
    @ObservedObject private var store = LogStore.shared
    @State private var filter: LogCategory?

    private var visible: [LogStore.LogLine] {
        guard let filter else { return store.lines }
        return store.lines.filter { $0.category == filter }
    }

    var body: some View {
        VStack(spacing: 0) {
            chips
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(visible) { line in
                            Text(verbatim: line.text)
                                .font(.system(.caption2, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(line.id)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onChange(of: visible.last?.id) { _, last in
                    if let last { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onAppear {
                    if let last = visible.last?.id { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
        .navigationTitle(Text(verbatim: "ログ"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { UIPasteboard.general.string = store.exportText() } label: { Text(verbatim: "コピー") }
                ShareLink(item: store.exportText()) { Image(systemName: "square.and.arrow.up") }
                Button(role: .destructive) { store.clear() } label: { Image(systemName: "trash") }
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("all", selected: filter == nil) { filter = nil }
                ForEach(LogCategory.allCases, id: \.self) { c in
                    chip(c.rawValue, selected: filter == c) { filter = c }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? Color.brand : Color.surfaceAlt, in: Capsule())
                .foregroundStyle(selected ? Color.onBrand : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - ぼやけインスペクタ

struct BlurInspectorView: View {
    @EnvironmentObject private var engine: ScanEngine
    @State private var limit = 300
    @State private var ranking: [(id: String, variance: Float, isBlurry: Bool)] = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                thresholds
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(ranking, id: \.id) { item in
                        cell(item)
                    }
                }
                if engine.scannedCount > limit && limit < 3_000 {
                    Button { limit += 300; reload() } label: { Text(verbatim: "さらに表示（+300）") }
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(8)
        }
        .navigationTitle(Text(verbatim: "ぼやけインスペクタ"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .onAppear { reload() }
    }

    private func reload() { ranking = engine.sharpnessRanking(limit: limit) }

    private var thresholds: some View {
        let t = BlurDetector.Thresholds.self
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "現在のしきい値（デスクトップ画像で較正。実機で要確認）")
                .font(.caption.weight(.semibold))
            Text(verbatim: "scaleRatio(224px分散/112px分散) < \(t.scaleRatioThreshold)")
            Text(verbatim: "分散 < \(t.varianceCeiling) かつ ≥ \(t.varianceFloor)")
            Text(verbatim: "外周除外 \(t.borderExcluded)px / 解析 \(t.side)px / σ \(t.gaussianRadius)")
            Text(verbatim: "数値 = 224px ラプラシアン分散（低い順 先頭 \(limit) 枚）。ぼやけタグ = 保存済み判定")
                .foregroundStyle(Color.secondary)
        }
        .font(.system(.caption2, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(_ item: (id: String, variance: Float, isBlurry: Bool)) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { AssetImage(id: item.id, side: 130) }
            .overlay(alignment: .bottomLeading) {
                Text(verbatim: String(format: "%.1f", item.variance))
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .padding(.horizontal, 4)
                    .background(Color.black.opacity(0.65))
                    .foregroundStyle(Color.white)
            }
            .overlay(alignment: .topTrailing) {
                if item.isBlurry {
                    Text(verbatim: "ぼやけ")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 4)
                        .background(Color.caution)
                        .foregroundStyle(Color.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
#endif
