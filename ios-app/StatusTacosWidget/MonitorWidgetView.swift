import SwiftUI
import WidgetKit

struct MonitorWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: MonitorEntry

    private var monitors: [WidgetMonitor] { entry.configuration.monitors(entry.snapshot.monitors) }

    var body: some View {
        content
            .containerBackground(.background, for: .widget)
            .widgetURL(singleLink)
    }

    @ViewBuilder
    private var content: some View {
        let monitors = monitors
        let downCount = monitors.filter(\.isDown).count
        switch family {
        case .accessoryInline:
            InlineView(snapshot: entry.snapshot, monitors: monitors, downCount: downCount)
        case .accessoryCircular:
            CircularView(snapshot: entry.snapshot, total: monitors.count, downCount: downCount)
        case .accessoryRectangular:
            RectangularView(snapshot: entry.snapshot, monitors: monitors, downCount: downCount)
        default:
            #if os(watchOS)
            EmptyView()
            #else
            if entry.snapshot.notice == .signedOut {
                EmptyState(text: "Sign in to Status Tacos to see your monitors.")
            } else if entry.snapshot.monitors.isEmpty && entry.snapshot.notice == nil {
                EmptyState(text: "No monitors yet. Add one in Status Tacos.")
            } else {
                MonitorList(entry: entry, monitors: monitors, downCount: downCount, family: family,
                            isFullColor: renderingMode == .fullColor)
            }
            #endif
        }
    }

    /// Small and Lock Screen widgets have one tap target: the worst monitor, else the app.
    private var singleLink: URL? {
        #if os(watchOS)
        return monitors.first(where: \.isDown).map { SharedContainer.monitorURL(id: $0.id) }
        #else
        switch family {
        case .systemMedium, .systemLarge: nil
        default: monitors.first(where: \.isDown).map { SharedContainer.monitorURL(id: $0.id) }
        }
        #endif
    }
}

// MARK: - Home Screen

#if !os(watchOS)

private struct MonitorList: View {
    let entry: MonitorEntry
    let monitors: [WidgetMonitor]
    let downCount: Int
    let family: WidgetFamily
    let isFullColor: Bool

    private var maxRows: Int {
        switch family {
        case .systemSmall: 4
        case .systemMedium: 4
        default: 12
        }
    }

    var body: some View {
        let isSmall = family == .systemSmall
        VStack(alignment: .leading, spacing: 8) {
            Header(downCount: downCount, total: monitors.count, filter: entry.configuration.filterSummary,
                   isCompact: isSmall, isFullColor: isFullColor)

            Group {
                if monitors.isEmpty {
                    Text(entry.configuration.mode == .down ? "No monitor is down." : "No monitor matches the filter.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if isSmall, downCount == 0 {
                    // Not enough room for a useful list. The header says it all.
                    EmptyView()
                } else {
                    Rows(monitors: isSmall ? monitors.filter(\.isDown) : monitors, maxRows: maxRows,
                         showsTenant: !isSmall && Set(monitors.compactMap(\.tenantName)).count > 1,
                         detail: entry.configuration.detail, now: entry.date,
                         isLinked: !isSmall, isFullColor: isFullColor)
                }
            }
            // Old data stays visible, but dimmed, so it does not look live.
            .opacity(entry.snapshot.notice == nil ? 1 : 0.5)

            Spacer(minLength: 0)

            Footer(snapshot: entry.snapshot,
                   timeframe: entry.configuration.detail == .lastDown && entry.configuration.sort != .uptime
                       ? nil : entry.configuration.timeframe,
                   showsReload: !isSmall)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct Header: View {
    let downCount: Int
    let total: Int
    let filter: String?
    let isCompact: Bool
    let isFullColor: Bool

    var body: some View {
        let isUp = downCount == 0
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: isUp ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(isFullColor ? (isUp ? Brand.up : Brand.down) : .primary)
                    .widgetAccentable()
                Text(isUp ? "All up" : "\(downCount) down")
                    .fontWeight(.semibold)
                if !isCompact {
                    Spacer(minLength: 4)
                    Text(countText).font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(isCompact ? .title3 : .headline)

            if isCompact || filter != nil {
                Text([isCompact ? countText : nil, filter].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var countText: String { total == 1 ? "1 monitor" : "\(total) monitors" }
}

private struct Rows: View {
    let monitors: [WidgetMonitor]
    let maxRows: Int
    let showsTenant: Bool
    let detail: DetailOption
    let now: Date
    /// Medium and large widgets open the monitor on a tap.
    let isLinked: Bool
    let isFullColor: Bool

    var body: some View {
        // When more rows exist than fit, the last row says how many are hidden.
        let fits = monitors.count <= maxRows
        let shown = monitors.prefix(fits ? maxRows : maxRows - 1)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { monitor in
                if isLinked {
                    Link(destination: SharedContainer.monitorURL(id: monitor.id)) { row(monitor) }
                } else {
                    row(monitor)
                }
            }
            if !fits {
                Text("+ \(monitors.count - shown.count) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 12)
            }
        }
    }

    private func row(_ monitor: WidgetMonitor) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color(for: monitor))
                .frame(width: 6, height: 6)
                .widgetAccentable(monitor.isDown)

            Text(monitor.name)
                .font(.caption.weight(monitor.isDown ? .semibold : .regular))
                .foregroundStyle(monitor.health == .paused ? .secondary : .primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            detailText(for: monitor)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(detailStyle(for: monitor))
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// Down: for how long. It counts up without a reload. Else the tenant (when there are more) and
    /// the value of the right column.
    @ViewBuilder
    private func detailText(for monitor: WidgetMonitor) -> some View {
        if monitor.isDown, let since = monitor.downSince {
            Text(since, style: .relative)
        } else if monitor.health == .paused {
            Text("paused")
        } else {
            Text([showsTenant ? monitor.tenantName : nil, value(for: monitor)].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func value(for monitor: WidgetMonitor) -> String {
        switch detail {
        case .lastDown:
            guard let last = monitor.lastDownAt else { return "never down" }
            return "\(Format.durationWords(now.timeIntervalSince(last))) ago"
        case .uptime:
            return Format.uptime(monitor.uptime)
        case .downtime:
            return Format.downtimePercentage(uptime: monitor.uptime)
        }
    }

    /// Calm by default. Red when down, and the warning colors of the app when the uptime is low.
    private func detailStyle(for monitor: WidgetMonitor) -> AnyShapeStyle {
        guard isFullColor else { return AnyShapeStyle(.secondary) }
        if monitor.isDown { return AnyShapeStyle(Brand.down) }
        if detail != .lastDown, monitor.health != .paused, let uptime = monitor.uptime, uptime < 95 {
            return AnyShapeStyle(UptimeLevel(uptime).color)
        }
        return AnyShapeStyle(.secondary)
    }

    private func color(for monitor: WidgetMonitor) -> Color {
        guard isFullColor else { return monitor.isDown ? .primary : .secondary }
        switch monitor.health {
        case .up: return Brand.up
        case .down: return Brand.down
        case .paused, .pending: return Brand.paused
        }
    }
}

/// Time of the data, why it is old, and a reload button.
private struct Footer: View {
    let snapshot: WidgetSnapshot
    /// Shown when a value of the widget depends on it.
    let timeframe: WidgetTimeframe?
    let showsReload: Bool

    var body: some View {
        HStack(spacing: 4) {
            Group {
                switch snapshot.notice {
                case .noConnection:
                    Label("No connection · \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))",
                          systemImage: "wifi.slash")
                case .signedOut:
                    Label("Signed out", systemImage: "person.crop.circle.badge.xmark")
                case nil:
                    Text(["Updated \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))",
                          timeframe?.shortTitle].compactMap { $0 }.joined(separator: " · "))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            if showsReload {
                Spacer(minLength: 4)
                Button(intent: ReloadWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Reload")
            }
        }
    }
}

private struct EmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#endif

// MARK: - Lock Screen

private struct InlineView: View {
    let snapshot: WidgetSnapshot
    let monitors: [WidgetMonitor]
    let downCount: Int

    var body: some View {
        if snapshot.notice == .signedOut {
            Label("Status Tacos: signed out", systemImage: "person.crop.circle.badge.xmark")
        } else if downCount == 0 {
            Label("All \(monitors.count) up", systemImage: "checkmark.circle")
        } else if downCount == 1, let monitor = monitors.first {
            Label("\(monitor.name) down", systemImage: "xmark.circle")
        } else {
            Label("\(downCount) monitors down", systemImage: "xmark.circle")
        }
    }
}

private struct CircularView: View {
    let snapshot: WidgetSnapshot
    let total: Int
    let downCount: Int

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if snapshot.notice == .signedOut {
                Image(systemName: "person.crop.circle.badge.xmark")
            } else {
                VStack(spacing: 0) {
                    Image(systemName: downCount == 0 ? "checkmark" : "xmark")
                        .font(.body.weight(.bold))
                        .widgetAccentable()
                    Text(downCount == 0 ? "\(total)" : "\(downCount)")
                        .font(.caption.weight(.semibold))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.notice == .signedOut ? "Signed out"
                            : downCount == 0 ? "All \(total) monitors up" : "\(downCount) monitors down")
    }
}

private struct RectangularView: View {
    let snapshot: WidgetSnapshot
    let monitors: [WidgetMonitor]
    let downCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if snapshot.notice == .signedOut {
                Label("Signed out", systemImage: "person.crop.circle.badge.xmark").font(.headline)
                Text("Open Status Tacos to sign in.").font(.caption)
            } else {
                Label(downCount == 0 ? "All up" : "\(downCount) down",
                      systemImage: downCount == 0 ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.headline)
                    .widgetAccentable()
                if downCount == 0 {
                    Text(monitors.count == 1 ? "1 monitor" : "\(monitors.count) monitors").font(.caption)
                } else {
                    ForEach(monitors.filter(\.isDown).prefix(2)) { monitor in
                        Text(monitor.name).font(.caption).lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(snapshot.notice == .noConnection ? 0.6 : 1)
    }
}
