import Foundation

/// Remembers the volume of each app, by bundle identifier. Apps at 100% are not stored.
struct AppVolumeStore {
    private static let key = "mixer.appVolumes"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [String: Float] {
        let stored = defaults.dictionary(forKey: Self.key) ?? [:]
        return stored.compactMapValues { ($0 as? NSNumber)?.floatValue }
    }

    func save(_ volume: Float, for bundleIdentifier: String) {
        var volumes = load()
        volumes[bundleIdentifier] = volume < 1 ? volume : nil
        defaults.set(volumes, forKey: Self.key)
    }
}
