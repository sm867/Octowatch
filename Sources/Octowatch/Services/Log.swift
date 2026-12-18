import OSLog

enum Log {
    private static let logger = Logger(subsystem: "io.github.sm867.Octowatch", category: "app")

    static func warn(_ message: String, _ tag: String = "app") {
        logger.warning("[\(tag, privacy: .public)] \(message, privacy: .private)")
    }

    static func error(_ message: String, _ tag: String = "app") {
        logger.error("[\(tag, privacy: .public)] \(message, privacy: .private)")
    }
}
