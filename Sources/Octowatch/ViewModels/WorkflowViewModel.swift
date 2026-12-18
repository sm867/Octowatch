import Foundation
import SwiftUI

@Observable
@MainActor
final class WorkflowViewModel {
    // MARK: - State

    var isAuthenticated = false
    var username = ""
    var repos: [Repository] = []
    var isLoading = false
    var errorMessage: String?
    var showSettings = false
    var aggregateStatus: AggregateStatus = .idle
    var reposFolder: String = ""
    var repoSummaries: [RepoSummary] = []

    let settings = AppSettings()

    // MARK: - Private

    private let client = GHCLIClient()
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    private var refreshPending = false
    private var folderRevision = 0
    private var previousStatuses: [String: AggregateStatus] = [:]

    // MARK: - Init

    init() {
        let defaults = UserDefaults.standard
        reposFolder = defaults.string(forKey: "reposFolder") ?? ""
        settings.onIntervalChange = { [weak self] in self?.restartPolling() }
        refresh()
        observeWake()
    }

    deinit {
        pollingTask?.cancel()
        wakeTask?.cancel()
    }

    private func observeWake() {
        wakeTask = Task { [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didWakeNotification
            ).map({ _ in () })
            {
                do {
                    try await Task.sleep(for: .seconds(3))  // let the network come back
                } catch {
                    continue
                }
                await self?.tick()
            }
        }
    }

    func setReposFolder(_ path: String) {
        folderRevision += 1
        if path != reposFolder {
            reposFolder = path
            UserDefaults.standard.set(path, forKey: "reposFolder")
            settings.resetSelection()
        }
        repos = []
        previousStatuses = [:]
        repoSummaries = []
        aggregateStatus = .idle
        errorMessage = nil
        refresh()
    }

    func refresh() {
        Task { await tick() }
    }

    // Coalesce refreshes that arrive while a GitHub request is suspended.
    private func tick() async {
        guard !isLoading else {
            refreshPending = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        repeat {
            refreshPending = false
            await update(revision: folderRevision)
            if Task.isCancelled {
                if refreshPending { refresh() }
                return
            }
        } while refreshPending
    }

    private func update(revision: Int) async {
        if !isAuthenticated {
            do {
                let user = try await client.fetchAuthenticatedUser()
                username = user.login
                isAuthenticated = true
                NotificationService.requestPermission()
            } catch {
                if error is CancellationError { return }
                handleError(error)
                if case GHError.commandFailed = error {
                    if pollingTask == nil { startPolling() }
                } else {
                    stopPolling()
                }
                return
            }
        }
        guard revision == folderRevision else { return }
        if pollingTask == nil { startPolling() }
        await fetchStatuses(revision: revision)
    }

    private func discoverRepos() async throws -> [Repository] {
        guard !reposFolder.isEmpty else { return [] }
        let root = URL(fileURLWithPath: reposFolder)
        let local = await Task.detached { LocalRepoScanner.scan(root: root) }.value
        let repos = local.isEmpty ? [] : try await client.fetchRepositories(local)
        let sorted = repos.sorted { $0.fullName.lowercased() < $1.fullName.lowercased() }
        return sorted
    }

    /// Refreshes only the repos selected in Settings; hidden ones are never queried.
    private func fetchStatuses(revision: Int) async {
        if repos.isEmpty, !reposFolder.isEmpty {
            do {
                let discovered = try await discoverRepos()
                guard revision == folderRevision else { return }
                repos = discovered
                if !repos.isEmpty, !settings.hasSelection {
                    settings.selectedRepoFullNames = Set(repos.map(\.fullName))
                }
            } catch {
                guard revision == folderRevision else { return }
                Log.error("repository rediscovery failed: \(error)", "vm")
                handleError(error)
                return
            }
        }

        // GitHub canonicalizes the casing of owner and repository names.
        let canonical = Dictionary(uniqueKeysWithValues: repos.map { ($0.id, $0.fullName) })
        let selected = Set(settings.selectedRepoFullNames.map { canonical[$0.lowercased()] ?? $0 })
        if selected != settings.selectedRepoFullNames { settings.selectedRepoFullNames = selected }
        let activeRepos = repos.filter { selected.contains($0.fullName) }
        guard !activeRepos.isEmpty else {
            repoSummaries = []
            previousStatuses = [:]
            errorMessage = nil
            aggregateStatus = .idle
            return
        }

        do {
            let info = try await client.fetchRepoInfo(
                activeRepos.map { LocalRepo(owner: $0.owner.login, name: $0.name) })
            guard revision == folderRevision, selected == settings.selectedRepoFullNames else { return }
            // The status query also retries missing metadata without an extra round trip.
            for index in repos.indices where repos[index].isPrivate == nil {
                if let privacy = info[repos[index].fullName]?.isPrivate {
                    repos[index].isPrivate = privacy
                }
            }
            let summaries = StatusAggregator.summaries(activeRepos: activeRepos, infoByName: info)
            errorMessage = nil
            if summaries.contains(where: { $0.status == .unavailable }) {
                errorMessage = "Some repository checks are unavailable. Check access and refresh."
            }
            notifyChanges(summaries)
            repoSummaries = summaries
            aggregateStatus = StatusAggregator.aggregate(summaries)
        } catch {
            guard revision == folderRevision, selected == settings.selectedRepoFullNames else { return }
            handleError(error)
        }
    }

    // MARK: - Polling

    func startPolling() {
        stopPolling()
        let interval = settings.pollingInterval
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(interval))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                await self?.tick()
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func restartPolling() {
        if isAuthenticated {
            startPolling()
        }
    }

    // MARK: - Notifications

    private func notifyChanges(_ summaries: [RepoSummary]) {
        var current: [String: AggregateStatus] = [:]
        for repo in summaries {
            if repo.status == .unavailable {
                current[repo.fullName] = previousStatuses[repo.fullName]
                continue
            }
            current[repo.fullName] = repo.status
            guard let previous = previousStatuses[repo.fullName] else { continue }
            guard previous != repo.status else { continue }

            if repo.status == .failed {
                NotificationService.sendStatusChanged(
                    repo: repo, passed: false, playSound: settings.notificationSoundEnabled)
            } else if repo.status == .allGreen, previous == .inProgress || previous == .failed {
                NotificationService.sendStatusChanged(
                    repo: repo, passed: true, playSound: settings.notificationSoundEnabled)
            }
        }
        previousStatuses = current
    }

    private func handleError(_ error: Error) {
        guard !(error is CancellationError) else { return }
        Log.error("handleError: \(error.localizedDescription) (\(error))", "vm")
        if let ghError = error as? GHError, case .notAuthenticated = ghError {
            isAuthenticated = false
            stopPolling()
        }
        let active = repos.filter { settings.selectedRepoFullNames.contains($0.fullName) }
        repoSummaries = StatusAggregator.summaries(activeRepos: active, infoByName: [:])
        aggregateStatus = .unavailable
        errorMessage = error.localizedDescription
    }
}
