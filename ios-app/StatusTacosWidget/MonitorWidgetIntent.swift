import AppIntents
import WidgetKit

/// The settings of one widget. The user sets them with "Edit Widget".
/// Same options as the widget of the Mac app (notifier-app).
struct MonitorWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Monitors"
    static let description = IntentDescription("Pick the monitors this widget shows.")

    @Parameter(title: "Tenants", description: "Empty shows all tenants.")
    var tenants: [TenantEntity]?

    @Parameter(title: "Environments", description: "Empty shows all environments.")
    var environments: [EnvironmentOption]?

    @Parameter(title: "Show", default: .all)
    var mode: ListMode

    @Parameter(title: "Show paused monitors", default: false)
    var showsPaused: Bool

    @Parameter(title: "Right column", default: .uptime)
    var detail: DetailOption

    @Parameter(title: "Sort", default: .status)
    var sort: SortOption

    @Parameter(title: "Time frame", description: "For the uptime and the downtime.", default: .week)
    var timeframe: WidgetTimeframe

    init() {}

    /// The filtered monitors in the order of `sort`. Ties go on by name, then by ID.
    func monitors(_ monitors: [WidgetMonitor]) -> [WidgetMonitor] {
        filter(monitors).sorted { a, b in
            if let ordered = sort.ordered(a, b) { return ordered }
            let byName = a.name.localizedStandardCompare(b.name)
            return byName == .orderedSame ? a.id < b.id : byName == .orderedAscending
        }
    }

    /// The monitors that pass the filters of this widget.
    func filter(_ monitors: [WidgetMonitor]) -> [WidgetMonitor] {
        let tenantNames = Set((tenants ?? []).map(\.id))
        let environments = Set(environments ?? [])
        return monitors.filter { monitor in
            (tenantNames.isEmpty || tenantNames.contains(monitor.tenantName ?? ""))
                && (environments.isEmpty || environments.contains(EnvironmentOption(monitor)))
                && (showsPaused || monitor.health != .paused)
                && (mode == .all || monitor.isDown)
        }
    }

    /// A short text of the active filters, for example "PROD · Acme". Nil when nothing is filtered.
    var filterSummary: String? {
        var parts: [String] = []
        if let environments, !environments.isEmpty {
            parts.append(EnvironmentOption.allCases.filter(environments.contains).map(\.shortTitle).joined(separator: ", "))
        }
        if let tenants, !tenants.isEmpty {
            parts.append(tenants.count == 1 ? tenants[0].id : "\(tenants.count) tenants")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Loads the monitors again. A button in the widget runs it; WidgetKit then reloads the widget.
struct ReloadWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Reload Monitors"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}

// MARK: - Tenant

/// The tenant name is the ID: the widget filters by name.
struct TenantEntity: AppEntity {
    let id: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Tenant"
    static let defaultQuery = TenantQuery()

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct TenantQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [TenantEntity] {
        identifiers.map(TenantEntity.init)
    }

    /// The tenants of the last data that the widget loaded.
    func suggestedEntities() async throws -> [TenantEntity] {
        let names = Set((WidgetSnapshot.cached()?.monitors ?? []).compactMap(\.tenantName))
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(TenantEntity.init)
    }
}

// MARK: - Environment

enum EnvironmentOption: String, AppEnum {
    case prod, stage, dev, none

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Environment"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .prod: "Production",
        .stage: "Stage",
        .dev: "Development",
        .none: "No environment"
    ]

    init(_ monitor: WidgetMonitor) {
        switch monitor.environment {
        case "PROD": self = .prod
        case "STAGE": self = .stage
        case "DEV": self = .dev
        default: self = .none
        }
    }

    var shortTitle: String {
        switch self {
        case .prod: "PROD"
        case .stage: "STAGE"
        case .dev: "DEV"
        case .none: "No env"
        }
    }
}

// MARK: - Right column, sort, time frame

enum DetailOption: String, AppEnum {
    case lastDown, uptime, downtime

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Right column"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .lastDown: "Last downtime",
        .uptime: "Uptime %",
        .downtime: "Downtime %"
    ]
}

enum SortOption: String, AppEnum {
    case status, name, lastDown, uptime, tenant

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sort"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .status: "Down first",
        .name: "Name",
        .lastDown: "Last downtime, newest first",
        .uptime: "Uptime, lowest first",
        .tenant: "Tenant, then name"
    ]

    /// True or false when the sort key decides, nil on a tie. Monitors without a value come last.
    func ordered(_ a: WidgetMonitor, _ b: WidgetMonitor) -> Bool? {
        switch self {
        case .status:
            // Down, no data, paused, up. The longest outage on top.
            let rank: [WidgetMonitor.Health: Int] = [.down: 0, .pending: 1, .paused: 2, .up: 3]
            if a.health != b.health { return rank[a.health]! < rank[b.health]! }
            return a.isDown && a.downSince != b.downSince
                ? (a.downSince ?? .distantFuture) < (b.downSince ?? .distantFuture) : nil
        case .name:
            return nil
        case .lastDown:
            return a.lastDownAt == b.lastDownAt ? nil : (a.lastDownAt ?? .distantPast) > (b.lastDownAt ?? .distantPast)
        case .uptime:
            return a.uptime == b.uptime ? nil : (a.uptime ?? .infinity) < (b.uptime ?? .infinity)
        case .tenant:
            let order = (a.tenantName ?? "\u{10FFFF}").localizedStandardCompare(b.tenantName ?? "\u{10FFFF}")
            return order == .orderedSame ? nil : order == .orderedAscending
        }
    }
}

enum WidgetTimeframe: String, AppEnum, CaseIterable {
    case day, week, quarter

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Time frame"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .day: "24 hours",
        .week: "7 days",
        .quarter: "90 days"
    ]

    var shortTitle: String {
        switch self {
        case .day: "24h"
        case .week: "7d"
        case .quarter: "90d"
        }
    }
}

// MARK: - Mode

enum ListMode: String, AppEnum {
    case all, down

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .all: "All monitors",
        .down: "Only down monitors"
    ]
}
