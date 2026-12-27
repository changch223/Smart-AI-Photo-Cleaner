//
//  RootView.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import Photos

struct RootView: View {
    @EnvironmentObject private var access: PhotoAccess
    @EnvironmentObject private var engine: ScanEngine
    @StateObject private var router = Router()
    @ObservedObject private var link = DeepLink.shared
    @ObservedObject private var openAd = AppOpenAdManager.shared

    #if DEBUG
    @State private var debugSwipe: DebugSwipeInput?
    @State private var showWidgets = false
    #endif

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            content
            if openAd.isCovering { AppOpenCover() }
        }
        .environmentObject(router)
        .onChange(of: access.canRead && router.path.isEmpty, initial: true) { _, onHome in
            AppOpenAdManager.isHomeOnTop = onHome
        }
        .onChange(of: access.canRead, initial: true) { _, canRead in
            if canRead { engine.start() }
        }
        #if DEBUG
        .task(id: access.canRead) { await applyDebugRoute() }
        .fullScreenCover(isPresented: $showWidgets) { WidgetGallery() }
        .fullScreenCover(item: $debugSwipe) { input in
            SwipeCompareView(ids: input.ids, initialKeep: input.keep, bestID: input.best,
                             onFinish: { _, _ in debugSwipe = nil },
                             onCancel: { debugSwipe = nil })
        }
        #endif
    }

    @ViewBuilder
    private var content: some View {
        switch access.status {
        case .notDetermined:
            OnboardingView()
        case .denied, .restricted:
            AccessDeniedView()
        case .authorized, .limited:
            NavigationStack(path: $router.path) {
                HomeView()
                    .navigationDestination(for: Route.self) { route in
                        destination(for: route)
                    }
            }
            .onChange(of: link.pending, initial: true) { _, route in
                guard let route else { return }
                link.pending = nil
                guard DeepLink.canLeave(router.path, gameInProgress: router.isGameInProgress) else { return }
                if router.path.isEmpty { router.path = [route]; return }
                // 終わったパックの上に同じ画面を開いても作り直されないので、いったん閉じる
                router.popToRoot()
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if router.path.isEmpty { router.path = [route] }
                }
            }
        @unknown default:
            AccessDeniedView()
        }
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .pack:
            PackView()
        case .album:
            AlbumView()
        case .final(let month):
            MonthlyFinalView(month: month)
        case .calendar:
            YearCalendarView()
        case .themes:
            ThemesView()
        case .taste:
            TasteView()
        case .similar:
            SimilarReviewView()
        case .grid(let kind):
            AssetGridCleanupView(kind: kind)
        case .completion(let count, let bytes, let kind):
            CompletionView(count: count, bytes: bytes, kind: kind)
        case .settings:
            SettingsView()
        case .privacy:
            PrivacyView()
        #if DEBUG
        case .diagnostics:
            DiagnosticsView()
        #endif
        }
    }

    #if DEBUG
    private struct DebugSwipeInput: Identifiable {
        let id: String
        let ids: [String]
        let keep: Set<String>
        let best: String?
    }

    /// スクリーンショット撮影用: `-uiRoute <similar|blurry|screenshots|videos|settings|completion|swipe>`
    private func applyDebugRoute() async {
        guard access.canRead else { return }
        await GameStore.shared.seedIfRequested()
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-uiRoute"), let name = args[safe: i + 1] else { return }
        try? await Task.sleep(nanoseconds: 600_000_000)
        switch name {
        case "pack":
            for _ in 0..<120 where engine.similarGroups.count < 3 {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            router.path = [.pack]
        case "album": router.path = [.album]
        case "final": router.path = [.final(month: DayKey.month(Date()))]
        case "calendar": router.path = [.calendar]
        case "themes": router.path = [.themes]
        case "taste": router.path = [.taste]
        case "widgets": showWidgets = true
        case "similar": router.path = [.similar]
        case "blurry": router.path = [.grid(.blurry)]
        case "screenshots": router.path = [.grid(.screenshots)]
        case "videos": router.path = [.grid(.videos)]
        case "settings": router.path = [.settings]
        case "completion": router.path = [.completion(count: 12, bytes: 48_000_000, kind: .similar)]
        case "swipe":
            for _ in 0..<120 where engine.similarGroups.isEmpty {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard let g = engine.similarGroups.first else { return }
            let s = await BestShotPicker.suggestedKeep(for: g.assetIDs)
            debugSwipe = DebugSwipeInput(id: g.id, ids: g.assetIDs, keep: s.keep, best: s.best?.id)
        default: break
        }
    }
    #endif
}

#if DEBUG
/// ウィジェットの見た目を実寸で確認する
private struct WidgetGallery: View {
    var body: some View {
        let files = WidgetFiles.shared
        let n = UserDefaults.standard.integer(forKey: "widgetDays")
        let month = DayKey.month(Date())
        let s = n > 0 ? WidgetSnapshot(playedDays: Set((1...n).map { String(format: "%@-%02d", month, $0) }), albumCount: 24)
            : files?.load() ?? WidgetSnapshot()
        let photo = s.photoID == nil ? nil : files.flatMap { UIImage(contentsOfFile: $0.photoURL.path) }
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    box(148) { PackWidgetContent(size: .small, snapshot: s, date: Date()).padding(16) }
                    box(148) { PhotoWidgetContent(snapshot: s, photo: photo) }
                }
                box(310) { PackWidgetContent(size: .medium, snapshot: s, date: Date()).padding(16) }
                HStack {
                    PackWidgetContent(size: .circle, snapshot: s, date: Date()).frame(width: 60, height: 60).background(.gray.opacity(0.3), in: Circle())
                    PackWidgetContent(size: .rectangle, snapshot: s, date: Date()).frame(width: 150, height: 66)
                }
                box(148) { PhotoWidgetContent(snapshot: WidgetSnapshot(), photo: nil) }
            }
            .padding(.top, 30)
        }
    }
    private func box(_ width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: width, height: 148).background(WidgetColor.brand).clipShape(RoundedRectangle(cornerRadius: 22))
    }
}
#endif
