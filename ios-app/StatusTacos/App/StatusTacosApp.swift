import SwiftUI
import WidgetKit

@main
struct StatusTacosApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings: AppSettings
    @State private var auth: AuthStore
    @State private var api: APIClient
    @State private var push: PushStore
    @State private var router: NotificationRouter

    init() {
        Brand.registerFonts()
        #if DEBUG
        if let demo = DemoMode.fromLaunchArguments() {
            self.init(settings: demo.settings, auth: demo.auth, api: demo.api, push: demo.push, router: demo.router)
            return
        }
        #endif
        SharedContainer.moveSettingsToAppGroup()
        let settings = AppSettings(defaults: SharedContainer.defaults)
        let tokenStore = KeychainTokenStore()
        AuthStore.clearTokensAfterInstall(tokenStore)
        let auth = AuthStore(settings: settings, tokenStore: tokenStore)
        let api = APIClient(settings: settings, auth: auth)
        self.init(settings: settings, auth: auth, api: api, push: PushStore(api: api), router: NotificationRouter())
    }

    private init(settings: AppSettings, auth: AuthStore, api: APIClient, push: PushStore, router: NotificationRouter) {
        AppDelegate.push = push
        AppDelegate.router = router
        _settings = State(initialValue: settings)
        _auth = State(initialValue: auth)
        _api = State(initialValue: api)
        _push = State(initialValue: push)
        _router = State(initialValue: router)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(auth)
                .environment(api)
                .environment(push)
                .environment(router)
        }
    }
}

struct RootView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(APIClient.self) private var api
    @Environment(AppSettings.self) private var settings
    @Environment(PushStore.self) private var push
    @Environment(NotificationRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        Group {
            switch auth.phase {
            case .signedIn:
                NavigationStack(path: $router.path) {
                    MonitorListView(api: api)
                }
                // A new server or user gets a new list.
                .id(settings.serverURL)
            case .signedOut, .signingIn:
                LoginView()
            }
        }
        .task(id: auth.phase == .signedIn && scenePhase == .active) {
            // The Apple Watch app gets the sign-in, and the sign-out.
            WatchSync.shared.send(settings)
            // Registers this device for push alerts after sign-in and on every return to the app.
            if auth.phase == .signedIn && scenePhase == .active {
                await push.start()
            }
        }
        .onOpenURL { url in
            if let id = SharedContainer.monitorID(from: url), auth.phase == .signedIn {
                router.open(monitorID: id)
            }
        }
        // The widget loads with the tokens and the server of the app: show it the changes.
        .onChange(of: auth.phase) { WidgetCenter.shared.reloadAllTimelines() }
        .onChange(of: settings.serverURL) { WidgetCenter.shared.reloadAllTimelines() }
        .onChange(of: auth.phase) { _, phase in
            if phase == .signedOut {
                push.reset()
                router.path = []
            }
        }
    }
}
