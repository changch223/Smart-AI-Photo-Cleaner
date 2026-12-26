import SwiftUI
import UIKit
import GoogleMobileAds
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        MobileAds.shared.start(completionHandler: nil)
        InterstitialAdManager.shared.preload()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { DeepLink.shared.open(.pack) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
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
        ReviewPrompt.noteLaunch(launchCount: CleanupStats.launchCount)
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
                .onOpenURL { DeepLink.shared.open(url: $0) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                Log.ui("scene background")
                AppOpenAdManager.shared.handleDidEnterBackground()
            case .inactive:
                AppOpenAdManager.shared.handleWillReturn()
            case .active:
                Log.ui("scene active")
                AppOpenAdManager.shared.handleDidBecomeActive()
                photoAccess.refresh()
                WidgetSync.refresh()
            default:
                break
            }
        }
    }
}
