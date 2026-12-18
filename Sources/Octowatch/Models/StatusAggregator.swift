import Foundation

enum StatusAggregator {
    static func summaries(activeRepos: [Repository], infoByName: [String: GHCLIClient.RepoInfo]) -> [RepoSummary] {
        activeRepos.map { repo in
            let info = infoByName[repo.fullName]
            return RepoSummary(
                fullName: repo.fullName,
                name: repo.name,
                status: info == nil ? .unavailable : (info?.checks ?? .idle),
                openPRs: info?.openPRs,
                url: URL(string: repo.htmlUrl),
                lastActivity: info?.pushedAt)
        }
        .sorted {
            // Tier 0: failed/running; tier 1: open PRs (most first); tier 2: most recent activity.
            if $0.tier != $1.tier { return $0.tier < $1.tier }
            switch $0.tier {
            case 0:
                if $0.status.sortRank != $1.status.sortRank { return $0.status.sortRank < $1.status.sortRank }
            case 1:
                if $0.openPRs != $1.openPRs { return ($0.openPRs ?? 0) > ($1.openPRs ?? 0) }
            default:
                if $0.lastActivity != $1.lastActivity {
                    return ($0.lastActivity ?? .distantPast) > ($1.lastActivity ?? .distantPast)
                }
            }
            return $0.name.lowercased() < $1.name.lowercased()
        }
    }

    /// Worst status wins: any failure, then anything running, then healthy.
    static func aggregate(_ summaries: [RepoSummary]) -> AggregateStatus {
        if summaries.contains(where: { $0.status == .failed }) { return .failed }
        if summaries.contains(where: { $0.status == .unavailable }) { return .unavailable }
        if summaries.contains(where: { $0.status == .inProgress }) { return .inProgress }
        if summaries.contains(where: { $0.status == .allGreen }) { return .allGreen }
        return .idle
    }
}

// MARK: - Sorting

extension RepoSummary {
    var tier: Int {
        switch status {
        case .failed, .unavailable, .inProgress: return 0
        default: return (openPRs ?? 0) > 0 ? 1 : 2
        }
    }
}

extension AggregateStatus {
    /// Failing repos first, then running, unknown, and healthy last.
    var sortRank: Int {
        switch self {
        case .failed, .unavailable: return 0
        case .inProgress: return 1
        case .idle: return 2
        case .allGreen: return 3
        }
    }
}
