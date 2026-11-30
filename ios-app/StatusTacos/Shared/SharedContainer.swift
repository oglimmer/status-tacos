import Foundation

/// What the app and the widget share: the App Group defaults and the widget links.
enum SharedContainer {
    static let appGroup = "group.de.oglimmer.statustacos"
    static let widgetKind = "StatusTacosWidget"

    /// The settings live here, so the widget uses the same server and sign-in.
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    /// Copies the settings of versions before the widget from the standard defaults. Once.
    static func moveSettingsToAppGroup() {
        let shared = defaults
        let doneKey = "settings.movedToAppGroup"
        guard !shared.bool(forKey: doneKey) else { return }
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix("settings.") {
            shared.set(value, forKey: key)
        }
        shared.set(true, forKey: doneKey)
    }

    /// A tap on a monitor in the widget opens this URL. The app then shows the monitor.
    static func monitorURL(id: Int) -> URL { URL(string: "de.oglimmer.statustacos:/widget/monitor/\(id)")! }

    static func monitorID(from url: URL) -> Int? {
        let parts = url.pathComponents
        guard url.scheme == "de.oglimmer.statustacos", parts.count == 4, parts[1] == "widget", parts[2] == "monitor"
        else { return nil }
        return Int(parts[3])
    }
}

/// The custom keys of the notifications of the backend (PushMessage.java).
enum PushPayload {
    static func monitorID(from userInfo: [AnyHashable: Any]) -> Int? {
        switch userInfo["monitorId"] {
        case let value as Int: value
        case let value as NSNumber: value.intValue
        case let value as String: Int(value)
        default: nil
        }
    }
}

/// What the iPhone app sends to the Apple Watch app with WatchConnectivity: the server and the sign-in.
/// The watch then renews the tokens itself. No tokens: the iPhone app is signed out.
struct WatchContext: Codable, Sendable, Equatable {
    private static let key = "context"

    var serverURL: URL
    var issuerURL: URL
    var clientID: String
    var tokens: TokenSet?

    @MainActor
    init(settings: AppSettings, tokens: TokenSet?) {
        serverURL = settings.serverURL
        issuerURL = settings.issuerURL
        clientID = settings.clientID
        self.tokens = tokens
    }

    /// Reads an application context. Nil when it is empty or from an unknown version.
    init?(applicationContext: [String: Any]) {
        guard let data = applicationContext[Self.key] as? Data,
              let context = try? JSONDecoder().decode(Self.self, from: data)
        else { return nil }
        self = context
    }

    var applicationContext: [String: Any] {
        (try? JSONEncoder().encode(self)).map { [Self.key: $0] } ?? [:]
    }

    /// On the watch. It keeps its own renewed tokens: it takes the tokens of the iPhone only when it
    /// is signed out or the connection changed. The iPhone signed out: the watch signs out too.
    @MainActor
    func apply(settings: AppSettings, auth: AuthStore) {
        let sameConnection = settings.serverURL == serverURL && settings.issuerURL == issuerURL
            && settings.clientID == clientID
        if auth.phase == .signedIn, tokens == nil || !sameConnection {
            auth.endLocalSession(message: nil)
        }
        if !sameConnection {
            settings.serverURL = serverURL
            settings.issuerURL = issuerURL
            settings.clientID = clientID
        }
        if let tokens, auth.phase == .signedOut {
            auth.adopt(tokens)
        }
    }
}
