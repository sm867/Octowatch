import SwiftUI

struct RepoListView: View {
    let repos: [RepoSummary]
    let isLoading: Bool

    var body: some View {
        if repos.isEmpty && !isLoading {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "tray")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("No repositories selected")
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(repos) { repo in
                        RepoRow(repo: repo)
                        if repo.id != repos.last?.id {
                            Divider()
                                .padding(.horizontal, 16)
                        }
                    }
                }
            }
        }
    }
}

private struct RepoRow: View {
    let repo: RepoSummary

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                if repo.status == .inProgress {
                    PhaseAnimator([false, true]) { bright in
                        Circle().fill(repo.status.bubbleColor).opacity(bright ? 1 : 0.4)
                    } animation: { _ in .easeInOut(duration: 0.8) }
                    .frame(width: 10, height: 10)
                } else {
                    Image(systemName: repo.status == .unavailable ? repo.status.iconName : "circle.fill")
                        .foregroundStyle(repo.status.bubbleColor)
                        .frame(width: 10, height: 10)
                }

                Text(repo.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)

                Spacer()

                if let prs = repo.openPRs {
                    Label("\(prs)", systemImage: "arrow.triangle.pull")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(prs > 0 ? .primary : .tertiary)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open() {
        if let url = repo.url {
            if !NSWorkspace.shared.open(url) {
                Log.warn("repository link could not be opened: \(repo.fullName)", "ui")
            }
        } else {
            Log.warn("repository link unavailable repo=\(repo.fullName)", "ui")
        }
    }
}
