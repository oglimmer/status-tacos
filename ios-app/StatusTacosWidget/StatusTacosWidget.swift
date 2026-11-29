import SwiftUI
import WidgetKit

struct MonitorEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let configuration: MonitorWidgetIntent
}

struct MonitorProvider: AppIntentTimelineProvider {
    /// iOS gives a widget about 40 to 70 reloads a day. 15 minutes stays inside that.
    private static let reloadInterval: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> MonitorEntry {
        MonitorEntry(date: .now, snapshot: .preview, configuration: MonitorWidgetIntent())
    }

    /// The widget gallery wants an answer fast: it gets the last data, without network.
    func snapshot(for configuration: MonitorWidgetIntent, in context: Context) async -> MonitorEntry {
        let snapshot = context.isPreview ? (WidgetSnapshot.cached(configuration.timeframe) ?? .preview)
            : await WidgetSnapshot.load(configuration.timeframe)
        return MonitorEntry(date: .now, snapshot: snapshot, configuration: configuration)
    }

    func timeline(for configuration: MonitorWidgetIntent, in context: Context) async -> Timeline<MonitorEntry> {
        let snapshot = await WidgetSnapshot.load(configuration.timeframe)
        // Signed out: wait until the app signs in and reloads the widget.
        let policy: TimelineReloadPolicy = snapshot.notice == .signedOut
            ? .never : .after(.now.addingTimeInterval(Self.reloadInterval))
        return Timeline(entries: [MonitorEntry(date: .now, snapshot: snapshot, configuration: configuration)],
                        policy: policy)
    }
}

@main
struct StatusTacosWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: SharedContainer.widgetKind, intent: MonitorWidgetIntent.self,
                               provider: MonitorProvider()) { entry in
            MonitorWidgetView(entry: entry)
        }
        .configurationDisplayName("Monitors")
        .description("See which monitors are down. Edit the widget to filter by tenant and environment.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

extension WidgetSnapshot {
    static let preview = WidgetSnapshot(
        monitors: [
            WidgetMonitor(id: 1, name: "Website", tenantName: "Demo", environment: "PROD", health: .up, downSince: nil,
                          uptime: 100),
            WidgetMonitor(id: 2, name: "Checkout API", tenantName: "Demo", environment: "PROD", health: .down,
                          downSince: .now.addingTimeInterval(-1_260)),
            WidgetMonitor(id: 3, name: "Database", tenantName: "Demo", environment: "STAGE", health: .up, downSince: nil),
            WidgetMonitor(id: 4, name: "Status page", tenantName: "Demo", environment: nil, health: .up, downSince: nil),
        ],
        fetchedAt: .now)
}

#Preview(as: .systemMedium) {
    StatusTacosWidget()
} timeline: {
    MonitorEntry(date: .now, snapshot: .preview, configuration: MonitorWidgetIntent())
}

#Preview(as: .accessoryRectangular) {
    StatusTacosWidget()
} timeline: {
    MonitorEntry(date: .now, snapshot: .preview, configuration: MonitorWidgetIntent())
}
