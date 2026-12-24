import SwiftUI
import UIKit
import GoogleMobileAds

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {
        MobileAds.shared.start(completionHandler: nil)
        InterstitialAdManager.shared.preload()
        return true
    }
}

@main
struct Free_Photo_CleanUp_APPApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var photoAccess = PhotoAccess()
    @StateObject private var engine = ScanEngine.shared
    @StateObject private var purchase = PurchaseManager.shared
    @StateObject private var game = GameStore.shared

    init() {
        LibraryIndexStore.removeLegacyFilesOnce()
        CleanupStats.registerLaunch()
        Log.ui("launch #\(CleanupStats.launchCount)")
        _ = PurchaseManager.shared
        Task { await PurchaseManager.shared.loadProduct() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.brand)
                .environmentObject(engine)
                .environmentObject(photoAccess)
                .environmentObject(purchase)
                .environmentObject(game)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                Log.ui("scene background")
                AppOpenAdManager.shared.handleDidEnterBackground()
            case .active:
                Log.ui("scene active")
                AppOpenAdManager.shared.handleDidBecomeActive()
                photoAccess.refresh()
            default:
                break
            }
        }
    }
}
