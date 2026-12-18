import Foundation

// MARK: - GitHub User

struct GitHubUser: Codable, Sendable {
    let login: String
    let id: Int
    let avatarUrl: String
}

// MARK: - Repository

struct Repository: Sendable, Identifiable {
    var id: String { fullName.lowercased() }
    let name: String
    let fullName: String
    let owner: RepositoryOwner
    var isPrivate: Bool?
    let htmlUrl: String
    let defaultBranch: String?

}

struct RepositoryOwner: Sendable {
    let login: String
}

// MARK: - Aggregate Status

enum AggregateStatus: Sendable {
    case idle
    case allGreen
    case inProgress
    case failed
    case unavailable

    var iconName: String {
        switch self {
        case .idle: return "circle.dashed"
        case .allGreen: return "checkmark.circle.fill"
        case .inProgress: return "clock.arrow.circlepath"
        case .failed: return "xmark.circle.fill"
        case .unavailable: return "questionmark.circle.fill"
        }
    }
}

// MARK: - Repo Summary

struct RepoSummary: Identifiable, Sendable {
    let fullName: String
    let name: String
    let status: AggregateStatus
    let openPRs: Int?
    let url: URL?
    var lastActivity: Date? = nil
    var id: String { fullName }
}
