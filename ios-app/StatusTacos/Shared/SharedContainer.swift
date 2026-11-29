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
