import SwiftUI
import SwiftData
import UIKit
import UserNotifications

final class PocketChefNotificationAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in
            LocalNotificationManager.shared.recordDelivery(userInfo: notification.request.content.userInfo)
        }
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            await LocalNotificationManager.shared.handleResponse(userInfo: response.notification.request.content.userInfo)
        }
        completionHandler()
    }
}

@main
struct PocketChefApp: App {
    @UIApplicationDelegateAdaptor(PocketChefNotificationAppDelegate.self)
    private var notificationAppDelegate
    @StateObject private var viewModel: AppViewModel

    init() {
        FirebaseBootstrap.configureIfAvailable()
        _viewModel = StateObject(
            wrappedValue: AppViewModel(useDefaultAPIClient: !Self.isUITestNoAPIEnabled)
        )
    }

    private static var isUITestInMemoryStoreEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-in-memory-store")
    }

    private static var isUITestNoAPIEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-no-api")
    }

    private var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            PantryItem.self,
            WasteLogEntry.self,
            MacroGoal.self,
            AppSettings.self,
            MealPlanWeekRecord.self,
            FoodIntakeLog.self,
            ShoppingPurchaseEvent.self,
            UserSavedMeal.self
        ])

        let primaryConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: isUITestInMemoryStoreEnabled
        )

        do {
            return try ModelContainer(for: schema, configurations: [primaryConfig])
        } catch {
            // Keep the app usable even if the primary persistent store cannot be opened.
            let fallbackConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [fallbackConfig])
            } catch {
                preconditionFailure("Failed to create ModelContainer (primary and fallback): \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(viewModel)
        }
        .modelContainer(sharedModelContainer)
    }
}
