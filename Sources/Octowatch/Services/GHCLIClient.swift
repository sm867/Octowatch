import Foundation

enum GHError: LocalizedError {
    case notInstalled
    case notAuthenticated
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "GitHub CLI (gh) not found. Install it with `brew install gh`."
        case .notAuthenticated:
            return "gh is not signed in. Run `gh auth login` in Terminal."
        case .commandFailed(let message):
            return message
        }
    }
}

/// Talks to GitHub exclusively through the `gh` CLI, so the app never handles tokens.
actor GHCLIClient {
    private static let searchPaths = [
        "/opt/homebrew/bin/gh",
        "/usr/local/bin/gh",
        "/usr/bin/gh",
    ]

    private let dateFormatter = ISO8601DateFormatter()

    // MARK: - API

    func fetchAuthenticatedUser() async throws -> GitHubUser {
        let data = try await run(["api", "-H", "Accept: application/vnd.github+json", "user"])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let user = try decoder.decode(GitHubUser.self, from: data)
        return user
    }

    /// Resolves local clones to GitHub repos in batched GraphQL calls; keep unresolved clones visible for retries.
    func fetchRepositories(_ local: [LocalRepo]) async throws -> [Repository] {
        let selection = "name nameWithOwner isPrivate url owner { login } defaultBranchRef { name }"
        let fetched = try await queryBatches(local, selection: selection)
        let byName = Dictionary(fetched, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return local.compactMap { clone in
            let key = "\(clone.owner)/\(clone.name)"
            let repo = byName[key]
            let fullName = repo?["nameWithOwner"] as? String ?? key
            guard seen.insert(fullName.lowercased()).inserted else { return nil }
            return Repository(
                name: repo?["name"] as? String ?? clone.name, fullName: fullName,
                owner: RepositoryOwner(login: (repo?["owner"] as? [String: Any])?["login"] as? String ?? clone.owner),
                isPrivate: repo?["isPrivate"] as? Bool,
                htmlUrl: repo?["url"] as? String ?? "https://github.com/\(key)",
                defaultBranch: (repo?["defaultBranchRef"] as? [String: Any])?["name"] as? String)
        }
    }

    struct RepoInfo: Sendable {
        let isPrivate: Bool?
        let openPRs: Int?
        /// Rollup of all checks on the default branch's head commit; nil when it has none.
        let checks: AggregateStatus?
        let pushedAt: Date?
    }

    /// Open PR count and head-commit check state, keyed by "owner/name".
    func fetchRepoInfo(_ repos: [LocalRepo]) async throws -> [String: RepoInfo] {
        let selection =
            "isPrivate pushedAt pullRequests(states: OPEN) { totalCount } "
            + "defaultBranchRef { target { ... on Commit { statusCheckRollup { state } } } }"

        var result: [String: RepoInfo] = [:]
        for (key, repo) in try await queryBatches(repos, selection: selection, checkingStatuses: true) {
            let prs = (repo["pullRequests"] as? [String: Any])?["totalCount"] as? Int
            let rollup = ((repo["defaultBranchRef"] as? [String: Any])?["target"] as? [String: Any])?[
                "statusCheckRollup"] as? [String: Any]

            let checks: AggregateStatus?
            switch rollup?["state"] as? String {
            case "SUCCESS": checks = .allGreen
            case "FAILURE", "ERROR": checks = .failed
            case "PENDING", "EXPECTED": checks = .inProgress
            case nil: checks = nil
            default: checks = .unavailable
            }
            let pushedAt = (repo["pushedAt"] as? String).flatMap { dateFormatter.date(from: $0) }
            result[key] = RepoInfo(
                isPrivate: repo["isPrivate"] as? Bool, openPRs: prs, checks: checks, pushedAt: pushedAt)
        }
        return result
    }

    // MARK: - GraphQL

    private static let batchSize = 50

    /// Runs one aliased `repository(...)` query per batch of repos; returns objects keyed by "owner/name".
    private func queryBatches(
        _ repos: [LocalRepo], selection: String, checkingStatuses: Bool = false
    ) async throws -> [(String, [String: Any])] {
        // Names come from local git config, so only allow GitHub's own charset in the query.
        let safe = repos.filter { Self.isSafe($0.owner) && Self.isSafe($0.name) }
        if safe.count != repos.count {
            let bad = repos.filter { !(Self.isSafe($0.owner) && Self.isSafe($0.name)) }
            Log.warn("skipping \(bad.count) repos with unsafe names: \(bad)", "gh")
        }
        var out: [(String, [String: Any])] = []

        for start in stride(from: 0, to: safe.count, by: Self.batchSize) {
            let batch = Array(safe[start..<min(start + Self.batchSize, safe.count)])
            let fields = batch.enumerated().map { index, item in
                "r\(index): repository(owner: \"\(item.owner)\", name: \"\(item.name)\") { \(selection) }"
            }.joined(separator: " ")

            // gh exits non-zero if any single repo is unresolvable, but still prints the rest.
            let data = try await run(["api", "graphql", "-f", "query={ \(fields) }"], tolerateErrors: true)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let dataObject = root["data"] as? [String: Any]
            else {
                throw GHError.commandFailed("GitHub returned no repository data. Try refreshing.")
            }
            var unavailable = Set<String>()
            if let errors = root["errors"] as? [[String: Any]], !errors.isEmpty {
                Log.warn("graphql errors: \(errors)", "gh")
                if checkingStatuses {
                    for error in errors {
                        guard let alias = (error["path"] as? [Any])?.first as? String,
                            dataObject.keys.contains(alias)
                        else {
                            throw GHError.commandFailed("GitHub returned incomplete checks. Refresh to retry.")
                        }
                        unavailable.insert(alias)
                    }
                }
            }

            for (index, item) in batch.enumerated() {
                guard !unavailable.contains("r\(index)") else { continue }
                if let repo = dataObject["r\(index)"] as? [String: Any] {
                    out.append(("\(item.owner)/\(item.name)", repo))
                } else {
                    Log.warn("repo \(item.owner)/\(item.name): not returned (inaccessible?)", "gh")
                }
            }
        }
        return out
    }

    private static func isSafe(_ name: String) -> Bool {
        !name.isEmpty
            && name.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" || $0 == "."
            }
    }

    // MARK: - Process

    private func run(_ arguments: [String], tolerateErrors: Bool = false) async throws -> Data {
        guard let ghPath = Self.searchPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            Log.error("gh not found in \(Self.searchPaths)", "gh")
            throw GHError.notInstalled
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ghPath)
        process.arguments = arguments

        // GUI apps start with a minimal PATH; gh may need git and friends.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["GH_PROMPT_DISABLED"] = "1"
        env["NO_COLOR"] = "1"
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        let control = DispatchQueue(label: "Octowatch.gh.control")
        let timeout = DispatchWorkItem { Self.stop(process, on: control) }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try process.run()
            if Task.isCancelled { control.async { Self.stop(process, on: control) } }
            control.asyncAfter(deadline: .now() + 45, execute: timeout)
            defer { timeout.cancel() }

            async let outputData = Self.drain(stdout.fileHandleForReading)
            async let errorData = Self.drain(stderr.fileHandleForReading)
            let (output, errData) = await (outputData, errorData)
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    process.waitUntilExit()
                    continuation.resume()
                }
            }
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else {
                if process.terminationReason == .uncaughtSignal {
                    throw GHError.commandFailed("gh exited on signal \(process.terminationStatus)")
                }
                // gh exits with 4 when authentication is required.
                if process.terminationStatus == 4 { throw GHError.notAuthenticated }
                let message = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if message.localizedCaseInsensitiveContains("gh auth login") {
                    throw GHError.notAuthenticated
                }
                if tolerateErrors, !output.isEmpty {
                    Log.warn("gh returned partial output: \(message)", "gh")
                    return output
                }
                throw GHError.commandFailed(message.isEmpty ? "gh failed (exit \(process.terminationStatus))" : message)
            }
            return output
        } onCancel: {
            control.async { Self.stop(process, on: control) }
        }
    }

    private static func drain(_ handle: FileHandle) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: handle.readDataToEndOfFile())
            }
        }
    }

    private static func stop(_ process: Process, on queue: DispatchQueue) {
        guard process.isRunning else { return }
        process.terminate()
        queue.asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}
