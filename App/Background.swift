import UIKit
import BackgroundTasks

@MainActor
final class BackgroundDelegate: NSObject, UIApplicationDelegate {
    static let processingID = "app.playdrop.offline.prepare"
    static let sessionID = "app.playdrop.offline.video.v1"

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingID, using: .main) { task in
            MainActor.assumeIsolated { Library.shared.process(task) }
        }
        Library.shared.connect()
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == Self.sessionID else { completionHandler(); return }
        Library.shared.eventsCompletion = completionHandler
        Library.shared.connect()
    }
}
