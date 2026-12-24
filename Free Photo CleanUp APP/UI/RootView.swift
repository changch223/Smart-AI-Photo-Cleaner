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

    #if DEBUG
    @State private var debugSwipe: DebugSwipeInput?
    #endif

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            content
        }
        .environmentObject(router)
        .onChange(of: access.canRead, initial: true) { _, canRead in
            if canRead { engine.start() }
        }
        #if DEBUG
        .task(id: access.canRead) { await applyDebugRoute() }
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
