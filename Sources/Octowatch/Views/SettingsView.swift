import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: WorkflowViewModel
    let onBack: () -> Void

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let intervals: [(label: String, value: TimeInterval)] = [
        ("1 minute", 60),
        ("5 minutes", 300),
        ("15 minutes", 900),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Settings")
                    .font(.headline)

                Spacer()

                // Invisible balance element
                Label("Back", systemImage: "chevron.left")
                    .hidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Polling interval
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Polling Interval")
                            .font(.callout.bold())

                        Picker("", selection: Binding(
                            get: { viewModel.settings.pollingInterval },
                            set: { viewModel.settings.pollingInterval = $0 }
                        )) {
                            ForEach(intervals, id: \.value) { interval in
                                Text(interval.label).tag(interval.value)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Divider()

                    // Launch at Login
                    Toggle("Launch at Login", isOn: $launchAtLogin)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .onChange(of: launchAtLogin) { _, newValue in
                            do {
                                if newValue {
                                    try SMAppService.mainApp.register()
                                } else {
                                    try SMAppService.mainApp.unregister()
                                }
                            } catch {
                                Log.error("launch at login change failed: \(error)", "ui")
                                launchAtLogin = SMAppService.mainApp.status == .enabled
                            }
                        }

                    // Notification sounds
                    Toggle("Notification Sounds", isOn: Binding(
                        get: { viewModel.settings.notificationSoundEnabled },
                        set: { viewModel.settings.notificationSoundEnabled = $0 }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    Divider()

                    // Repos folder
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Repositories Folder")
                            .font(.callout.bold())

                        Text(viewModel.reposFolder.isEmpty ? "Not set" : viewModel.reposFolder)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)

                        Button("Choose Folder…") {
                            FolderPicker.choose { viewModel.setReposFolder($0) }
                        }
                        .controlSize(.small)
                    }

                    Divider()

                    // Repo selection
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Repositories")
                                .font(.callout.bold())

                            Spacer()

                            Text("\(viewModel.settings.selectedRepoFullNames.count) selected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if viewModel.repos.isEmpty {
                            Text("No GitHub clones found in the folder.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(viewModel.repos) { repo in
                                Toggle(isOn: Binding(
                                    get: {
                                        viewModel.settings.selectedRepoFullNames.contains(repo.fullName)
                                    },
                                    set: { enabled in
                                        if enabled {
                                            viewModel.settings.selectedRepoFullNames.insert(repo.fullName)
                                        } else {
                                            viewModel.settings.selectedRepoFullNames.remove(repo.fullName)
                                        }
                                    }
                                )) {
                                    VStack(alignment: .leading) {
                                        Text(repo.fullName)
                                            .font(.callout)
                                        if repo.isPrivate == nil {
                                            Text("Unavailable").font(.caption2).foregroundStyle(.secondary)
                                        } else if repo.isPrivate == true {
                                            Text("Private")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }
}
