import AppIntents
import SwiftUI

/// Filter and sort of the watch list. The same options as the widget on the iPhone.
struct WatchSettingsView: View {
    @Environment(WatchMonitors.self) private var store

    var body: some View {
        @Bindable var store = store
        List {
            Section {
                Toggle("Only down", isOn: $store.filter.onlyDown)
                Toggle("Paused monitors", isOn: $store.filter.showsPaused)
                Picker("Sort", selection: $store.filter.sort) {
                    ForEach(SortOption.allCases, id: \.self) { Text(title($0)).tag($0) }
                }
                Picker("Time frame", selection: $store.filter.timeframe) {
                    ForEach(WidgetTimeframe.allCases, id: \.self) { Text(title($0)).tag($0) }
                }
            } footer: {
                Text("Down monitors always come first.")
            }

            Section {
                ForEach(EnvironmentOption.allCases, id: \.self) { environment in
                    checkRow(title(environment), isOn: store.filter.environments.contains(environment)) {
                        store.filter.environments.formSymmetricDifference([environment])
                    }
                }
            } header: {
                Text("Environments")
            } footer: {
                Text("None selected: all.")
            }

            if !store.tenantNames.isEmpty {
                Section {
                    ForEach(store.tenantNames, id: \.self) { tenant in
                        checkRow(tenant, isOn: store.filter.tenants.contains(tenant)) {
                            store.filter.tenants.formSymmetricDifference([tenant])
                        }
                    }
                } header: {
                    Text("Tenants")
                } footer: {
                    Text("None selected: all.")
                }
            }

            if store.filter != WatchFilter() {
                Button("Reset", role: .destructive) { store.filter = WatchFilter() }
            }
        }
        .navigationTitle("Filter")
    }

    private func checkRow(_ title: String, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack {
                Text(title)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(Brand.teal) }
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func title<T: AppEnum>(_ value: T) -> String {
        T.caseDisplayRepresentations[value].map { String(localized: $0.title) } ?? "\(value)"
    }
}
