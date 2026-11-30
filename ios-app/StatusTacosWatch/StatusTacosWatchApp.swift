import SwiftUI
import UserNotifications
import WatchConnectivity
import WatchKit
import WidgetKit

@main
struct StatusTacosWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @State private var settings: AppSettings
    @State private var auth: AuthStore
    @State private var monitors: WatchMonitors
    @State private var router: WatchRouter
    @State private var phone: PhoneSync

    init() {
        let settings = AppSettings(defaults: SharedContainer.defaults)
        let tokenStore = KeychainTokenStore()
        AuthStore.clearTokensAfterInstall(tokenStore)
        let auth = AuthStore(settings: settings, tokenStore: tokenStore)
        _settings = State(initialValue: settings)
        _auth = State(initialValue: auth)
        _monitors = State(initialValue: WatchMonitors(auth: auth, api: APIClient(settings: settings, auth: auth)))
        let router = WatchRouter()
        // Set before the first notification tap arrives.
        WatchAppDelegate.router = router
        _router = State(initialValue: router)
        let phone = PhoneSync(settings: settings, auth: auth)
        phone.start()
        _phone = State(initialValue: phone)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(settings)
                .environment(auth)
                .environment(monitors)
                .environment(router)
        }
    }
}

struct WatchRootView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(AppSettings.self) private var settings
    @Environment(WatchRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        Group {
            if auth.phase == .signedIn {
                NavigationStack(path: $router.path) {
                    WatchMonitorList()
                }
                .id(settings.serverURL)
            } else {
                SignedOutView(message: auth.errorMessage)
            }
        }
        .onOpenURL { url in
            if let id = SharedContainer.monitorID(from: url) { router.path = [id] }
        }
        .onChange(of: auth.phase) { _, phase in
            if phase == .signedOut { router.path = [] }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

private struct SignedOutView: View {
    let message: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "iphone")
                    .font(.title2)
                    .foregroundStyle(Brand.teal)
                Text("Open Status Tacos on your iPhone and sign in.")
                    .multilineTextAlignment(.center)
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}

/// The navigation path of the monitor list: monitor IDs.
@MainActor
@Observable
final class WatchRouter {
    var path: [Int] = []
}

/// Takes the sign-in of the iPhone app.
@MainActor
final class PhoneSync: NSObject, WCSessionDelegate {
    private let settings: AppSettings
    private let auth: AuthStore

    init(settings: AppSettings, auth: AuthStore) {
        self.settings = settings
        self.auth = auth
    }

    func start() {
        guard WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func apply(_ context: WatchContext?) {
        context?.apply(settings: settings, auth: auth)
    }

    /// The last context of the iPhone, also when it came while the watch app did not run.
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let context = WatchContext(applicationContext: session.receivedApplicationContext)
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let context = WatchContext(applicationContext: applicationContext)
        Task { @MainActor in self.apply(context) }
    }
}

/// Opens a monitor when the user taps one of its notifications. The iPhone forwards them to the watch.
final class WatchAppDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    static var router: WatchRouter?

    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let monitorID = PushPayload.monitorID(from: response.notification.request.content.userInfo)
        DispatchQueue.main.async {
            if let monitorID { Self.router?.path = [monitorID] }
            completionHandler()
        }
    }
}
