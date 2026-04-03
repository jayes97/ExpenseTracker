import BackgroundTasks
import UIKit

class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Register BGAppRefreshTask for periodic Gmail sync
        BackgroundSyncManager.shared.registerBackgroundTask()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Schedule the next background sync whenever the app backgrounds
        BackgroundSyncManager.shared.scheduleNextSync()
    }
}
