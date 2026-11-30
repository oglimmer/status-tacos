import Foundation

/// What the widget shows. The widget loads it from the server itself, so it does not need the app to run.
struct WidgetSnapshot: Codable, Equatable {
    /// Why the data is not live.
    enum Notice: String, Codable {
        case noConnection, signedOut
    }

    var monitors: [WidgetMonitor]
    var fetchedAt: Date
    var notice: Notice?

    /// One cache per time frame: widgets with other time frames have other uptimes.
    private static func cacheKey(_ timeframe: WidgetTimeframe) -> String { "widget.lastSnapshot.\(timeframe.rawValue)" }

    /// The last data from the server. Shown dimmed when the server cannot be reached.
    static func cached(_ timeframe: WidgetTimeframe = .week) -> WidgetSnapshot? {
        guard let data = SharedContainer.defaults.data(forKey: cacheKey(timeframe)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    fileprivate func cache(_ timeframe: WidgetTimeframe) {
        SharedContainer.defaults.set(try? JSONEncoder().encode(self), forKey: Self.cacheKey(timeframe))
    }

    fileprivate static func clearCache() {
        for timeframe in WidgetTimeframe.allCases {
            SharedContainer.defaults.removeObject(forKey: cacheKey(timeframe))
        }
    }

    /// Loads the monitors with the tokens and the server of the app.
    @MainActor
    static func load(_ timeframe: WidgetTimeframe) async -> WidgetSnapshot {
        let settings = AppSettings(defaults: SharedContainer.defaults)
        let auth = AuthStore(settings: settings)
        return await load(timeframe, auth: auth, api: APIClient(settings: settings, auth: auth))
    }

    /// Loads the monitors with the sign-in of the caller. The watch app uses it for its list.
    @MainActor
    static func load(_ timeframe: WidgetTimeframe, auth: AuthStore, api: APIClient) async -> WidgetSnapshot {
        guard auth.phase == .signedIn else {
            clearCache()
            return WidgetSnapshot(monitors: [], fetchedAt: .now, notice: .signedOut)
        }
        do {
            async let monitors = api.monitors()
            async let statuses = api.monitorStatuses()
            async let uptimes = loadUptimes(api, timeframe)
            let snapshot = WidgetSnapshot(
                monitors: WidgetMonitor.merge(monitors: try await monitors, statuses: try await statuses,
                                              uptimes: await uptimes),
                fetchedAt: .now)
            snapshot.cache(timeframe)
            return snapshot
        } catch {
            // The API client signs out when the tokens cannot be renewed.
            if auth.phase == .signedOut {
                clearCache()
                return WidgetSnapshot(monitors: [], fetchedAt: .now, notice: .signedOut)
            }
            var snapshot = cached(timeframe) ?? WidgetSnapshot(monitors: [], fetchedAt: .now)
            snapshot.notice = .noConnection
            return snapshot
        }
    }

    /// Uptime by monitor ID. The widget still works without it: an error gives no uptime.
    @MainActor
    private static func loadUptimes(_ api: APIClient, _ timeframe: WidgetTimeframe) async -> [Int: Double] {
        let pairs: [(Int, Double?)] = switch timeframe {
        case .day: ((try? await api.responseTimeHistory24hOfAllMonitors()) ?? []).map { ($0.monitorId, $0.uptimePercentage24h) }
        case .week: ((try? await api.uptimeStatsOfAllMonitors(period: .sevenDays)) ?? []).map { ($0.monitorId, $0.uptimePercentage) }
        case .quarter: ((try? await api.uptimeStatsOfAllMonitors(period: .ninetyDays)) ?? []).map { ($0.monitorId, $0.uptimePercentage) }
        }
        return Dictionary(pairs.compactMap { id, uptime in uptime.map { (id, $0) } }) { first, _ in first }
    }
}

struct WidgetMonitor: Codable, Hashable, Identifiable {
    enum Health: String, Codable {
        case down, pending, paused, up
    }

    let id: Int
    let name: String
    let tenantName: String?
    /// PROD, STAGE or DEV. Nil when not set.
    let environment: String?
    let health: Health
    /// Start of the current outage. Nil when up, and from older servers.
    let downSince: Date?
    /// The latest failed check. Nil when never down.
    var lastDownAt: Date? = nil
    /// Uptime in percent in the time frame of the widget. Nil without checks.
    var uptime: Double? = nil
    /// Checked, but no alerts. Optional, so the caches of older versions still load.
    var isSilent: Bool? = nil
    var lastCheckedAt: Date? = nil
    var lastResponseTimeMs: Int? = nil
    var lastStatusCode: Int? = nil

    var isDown: Bool { health == .down }

    /// Same rules as `MonitorSummary.health` in the app.
    static func merge(monitors: [MonitorDTO], statuses: [MonitorStatusDTO], uptimes: [Int: Double]) -> [WidgetMonitor] {
        let statusByID = Dictionary(statuses.map { ($0.monitorId, $0) }) { first, _ in first }
        return monitors.map { monitor in
            let status = statusByID[monitor.id]
            let health: Health = switch (monitor.state, status?.currentStatus) {
            case (.inactive, _): .paused
            case (_, .down): .down
            case (_, .up): .up
            default: .pending
            }
            return WidgetMonitor(
                id: monitor.id, name: monitor.name, tenantName: monitor.tenant?.name,
                environment: monitor.environment?.rawValue, health: health,
                downSince: health == .down ? status?.outageStartedAt : nil,
                lastDownAt: status?.lastDownAt, uptime: uptimes[monitor.id], isSilent: monitor.state == .silent,
                lastCheckedAt: status?.lastCheckedAt, lastResponseTimeMs: status?.lastResponseTimeMs,
                lastStatusCode: status?.lastStatusCode)
        }
    }
}
