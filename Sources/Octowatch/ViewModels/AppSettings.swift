import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored var onIntervalChange: (() -> Void)?

    // MARK: - Settings (persisted)

    var pollingInterval: TimeInterval = 300 {
        didSet {
            UserDefaults.standard.set(pollingInterval, forKey: "pollingIntervalSeconds")
            onIntervalChange?()
        }
    }

    var notificationSoundEnabled = true {
        didSet { UserDefaults.standard.set(notificationSoundEnabled, forKey: "notificationSoundEnabled") }
    }

    var selectedRepoFullNames: Set<String> = [] {
        didSet {
            if let data = try? JSONEncoder().encode(selectedRepoFullNames) {
                UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: "selectedRepos")
            }
        }
    }

    var hasSelection: Bool { UserDefaults.standard.object(forKey: "selectedRepos") != nil }

    func resetSelection() {
        selectedRepoFullNames = []
        UserDefaults.standard.removeObject(forKey: "selectedRepos")
    }

    init() {
        let defaults = UserDefaults.standard
        let seconds = defaults.double(forKey: "pollingIntervalSeconds")
        if seconds.isFinite, seconds > 0 { pollingInterval = seconds }
        notificationSoundEnabled = defaults.object(forKey: "notificationSoundEnabled") as? Bool ?? true
        if let json = defaults.string(forKey: "selectedRepos"),
            let names = try? JSONDecoder().decode(Set<String>.self, from: Data(json.utf8))
        {
            selectedRepoFullNames = names
        }
    }
}
