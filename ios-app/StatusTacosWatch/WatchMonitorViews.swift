import SwiftUI

struct WatchMonitorList: View {
    @Environment(WatchMonitors.self) private var store

    var body: some View {
        let monitors = store.sorted
        List {
            if let snapshot = store.snapshot {
                Section {
                    ForEach(monitors) { monitor in
                        NavigationLink(value: monitor.id) { MonitorRowView(monitor: monitor) }
                    }
                } header: {
                    Summary(monitors: monitors)
                } footer: {
                    Text([snapshot.notice == .noConnection
                              ? "No connection · \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))"
                              : "Updated \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened))",
                          store.filter.timeframe.shortTitle, store.filter.intent.filterSummary]
                        .compactMap { $0 }.joined(separator: " · "))
                }
                if monitors.isEmpty {
                    Text(snapshot.monitors.isEmpty ? "No monitors yet. Add one in the web app."
                         : store.filter.onlyDown ? "No monitor is down." : "No monitor matches the filter.")
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Monitors")
        .navigationDestination(for: Int.self) { WatchMonitorDetail(id: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { WatchSettingsView() } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                }
                .accessibilityLabel("Filter and sort")
            }
        }
        // A new time frame needs new uptimes.
        .task(id: store.filter.timeframe) {
            // Like the iPhone app, but slower: the watch saves battery.
            while !Task.isCancelled {
                await store.load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

private struct Summary: View {
    let monitors: [WidgetMonitor]

    var body: some View {
        let down = monitors.filter(\.isDown).count
        let paused = monitors.filter { $0.health == .paused }.count
        HStack {
            Text("\(down) down").foregroundStyle(down > 0 ? Brand.down : .secondary)
            Text("\(monitors.count - down - paused) up").foregroundStyle(Brand.up)
            Text("\(paused) paused").foregroundStyle(.secondary)
        }
        .font(.caption2.weight(.semibold))
    }
}

private struct MonitorRowView: View {
    let monitor: WidgetMonitor

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(monitor.color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(monitor.name)
                    .font(.headline)
                    .lineLimit(2)
                    .foregroundStyle(monitor.health == .paused ? .secondary : .primary)
                HStack(spacing: 4) {
                    if monitor.isDown, let since = monitor.downSince {
                        Text(since, style: .relative).foregroundStyle(Brand.down)
                    } else if monitor.health == .paused {
                        Text("paused")
                    } else {
                        Text(Format.uptime(monitor.uptime))
                    }
                    if monitor.isSilent == true {
                        Image(systemName: "bell.slash").foregroundStyle(Brand.silent)
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WatchMonitorDetail: View {
    let id: Int
    @Environment(WatchMonitors.self) private var store
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        if let monitor = store.monitor(id: id) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.healthText)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(monitor.color)
                        statusLine(monitor)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text([monitor.environment, monitor.tenantName].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    if let checked = monitor.lastCheckedAt {
                        LabeledContent("Last check", value: "\(Format.durationWords(Date.now.timeIntervalSince(checked))) ago")
                    }
                    LabeledContent("Response", value: Format.responseTime(monitor.lastResponseTimeMs))
                    LabeledContent("Status code", value: Format.statusCode(monitor.lastStatusCode))
                    LabeledContent("Uptime \(store.filter.timeframe.shortTitle)", value: Format.uptime(monitor.uptime))
                }
                Section("Monitoring") {
                    stateButton(.active, "Active", Brand.up, monitor)
                    stateButton(.silent, "Silent", Brand.silent, monitor)
                    stateButton(.inactive, "Paused", Brand.paused, monitor)
                }
            }
            .navigationTitle(monitor.name)
            .alert("Cannot change the monitor", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        } else {
            Text("Not found. It may have been deleted.").foregroundStyle(.secondary)
        }
    }

    private func statusLine(_ monitor: WidgetMonitor) -> Text {
        if monitor.isDown, let since = monitor.downSince {
            return Text("down for \(Text(since, style: .relative))")
        }
        guard let last = monitor.lastDownAt else { return Text("No downtime recorded") }
        return Text("last down \(Format.durationWords(Date.now.timeIntervalSince(last))) ago")
    }

    private func stateButton(_ state: MonitorState, _ title: String, _ color: Color, _ monitor: WidgetMonitor)
        -> some View {
        Button {
            Task {
                isSaving = true
                defer { isSaving = false }
                do {
                    try await store.setState(state, monitorID: monitor.id)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } label: {
            HStack {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title)
                Spacer()
                if monitor.state == state { Image(systemName: "checkmark") }
            }
        }
        .disabled(isSaving || monitor.state == state)
    }
}
