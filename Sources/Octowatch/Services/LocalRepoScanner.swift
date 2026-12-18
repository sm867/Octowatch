import Foundation

struct LocalRepo: Sendable, Hashable {
    let owner: String
    let name: String
}

enum LocalRepoScanner {
    private static let maxDepth = 2
    private static let skipped: Set<String> = ["node_modules", "build", "dist", "Pods", "vendor"]

    /// Finds git clones under `root` (the folder itself, its children and grandchildren)
    /// whose `origin` points to github.com.
    static func scan(root: URL) -> [LocalRepo] {
        var found: Set<LocalRepo> = []
        walk(root, depth: 0, into: &found)
        return found.sorted { ($0.owner, $0.name) < ($1.owner, $1.name) }
    }

    private static func walk(_ dir: URL, depth: Int, into found: inout Set<LocalRepo>) {
        let fm = FileManager.default
        let gitDir = dir.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: gitDir.path, isDirectory: &isDir) {
            if isDir.boolValue, let repo = originRepo(configURL: gitDir.appendingPathComponent("config")) {
                found.insert(repo)
            }
            return
        }

        guard depth < maxDepth else { return }
        let children: [URL]
        do {
            children = try fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])
        } catch {
            Log.error("cannot list \(dir.path): \(error)", "scan")
            return
        }
        for child in children {
            if skipped.contains(child.lastPathComponent) {
                continue
            }
            do {
                let values = try child.resourceValues(forKeys: [.isDirectoryKey])
                if values.isDirectory == true {
                    walk(child, depth: depth + 1, into: &found)
                }
            } catch {
                Log.warn("cannot inspect \(child.path): \(error)", "scan")
            }
        }
    }

    private static func originRepo(configURL: URL) -> LocalRepo? {
        let text: String
        do {
            text = try String(contentsOf: configURL, encoding: .utf8)
        } catch {
            Log.warn("cannot read git config \(configURL.path): \(error)", "scan")
            return nil
        }

        var inOrigin = false
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inOrigin = line == "[remote \"origin\"]"
            } else if inOrigin, line.hasPrefix("url") {
                guard let eq = line.firstIndex(of: "=") else { continue }
                let url = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                return parse(remoteURL: url)
            }
        }
        return nil
    }

    // Handles git@github.com:o/r(.git), ssh://git@github.com/o/r and https://github.com/o/r(.git)
    static func parse(remoteURL: String) -> LocalRepo? {
        let path: String
        let prefix = "git@github.com:"
        if remoteURL.lowercased().hasPrefix(prefix) {
            path = String(remoteURL.dropFirst(prefix.count))
        } else {
            guard let url = URLComponents(string: remoteURL),
                let scheme = url.scheme?.lowercased(), ["https", "http", "ssh", "git"].contains(scheme),
                url.host?.lowercased() == "github.com", url.path.hasPrefix("/")
            else { return nil }
            path = String(url.path.dropFirst())
        }
        var parts = path.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
        guard parts.allSatisfy({ part in
            !part.isEmpty && part != "." && part != ".." && part.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0))
            }
        }) else { return nil }
        return LocalRepo(owner: parts[0], name: parts[1])
    }
}
