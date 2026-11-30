import SwiftUI
import WidgetKit

/// The monitors of the watch app. Same data and same cache as the complications.
@MainActor
@Observable
final class WatchMonitors {
    private(set) var snapshot: WidgetSnapshot?
    /// What the list shows. The user sets it on the settings page of the watch app.
    var filter = WatchFilter.stored() {
        didSet { filter.store() }
    }
    @ObservationIgnored private let auth: AuthStore
    @ObservationIgnored private let api: APIClient

    init(auth: AuthStore, api: APIClient) {
        self.auth = auth
        self.api = api
        snapshot = WidgetSnapshot.cached(filter.timeframe)
    }

    /// Filtered, then down first, then no data, paused and up. Like the widget.
    var sorted: [WidgetMonitor] {
        filter.intent.monitors(snapshot?.monitors ?? [])
    }

    /// For the tenant filter.
    var tenantNames: [String] {
        Set((snapshot?.monitors ?? []).compactMap(\.tenantName))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func monitor(id: Int) -> WidgetMonitor? {
        snapshot?.monitors.first { $0.id == id }
    }

    func load() async {
        let tenants = tenantNames
        snapshot = await WidgetSnapshot.load(filter.timeframe, auth: auth, api: api)
        // The complication choices of the watch face have one per tenant.
        if tenantNames != tenants { WidgetCenter.shared.invalidateConfigurationRecommendations() }
    }

    func setState(_ state: MonitorState, monitorID: Int) async throws {
        _ = try await api.updateMonitorState(monitorID: monitorID, state: state)
        await load()
    }
}

extension WidgetMonitor {
    var state: MonitorState {
        if health == .paused { return .inactive }
        return isSilent == true ? .silent : .active
    }

    var color: Color {
        switch health {
        case .up: Brand.up
        case .down: Brand.down
        case .paused, .pending: Brand.paused
        }
    }

    var healthText: String {
        switch health {
        case .up: "Up"
        case .down: "Down"
        case .paused: "Paused"
        case .pending: "No data"
        }
    }
}

/// The settings of the watch list. Empty tenants or environments: all.
struct WatchFilter: Codable, Equatable {
    private static let key = "watch.filter"

    var tenants: Set<String> = []
    var environments: Set<EnvironmentOption> = []
    var onlyDown = false
    var showsPaused = true
    var sort: SortOption = .name
    var timeframe: WidgetTimeframe = .week

    static func stored() -> WatchFilter {
        SharedContainer.defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(WatchFilter.self, from: $0) } ?? WatchFilter()
    }

    func store() {
        SharedContainer.defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// The widget settings do the filtering and the sorting.
    var intent: MonitorWidgetIntent {
        let intent = MonitorWidgetIntent()
        intent.tenants = tenants.isEmpty ? nil : tenants.sorted().map(TenantEntity.init)
        intent.environments = environments.isEmpty ? nil : EnvironmentOption.allCases.filter(environments.contains)
        intent.mode = onlyDown ? .down : .all
        intent.showsPaused = showsPaused
        intent.sort = sort
        intent.timeframe = timeframe
        return intent
    }
}

extension EnvironmentOption: Codable {}
extension SortOption: Codable {}
extension WidgetTimeframe: Codable {}
