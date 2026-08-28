import Foundation

public final class ProfileStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(
        defaults: UserDefaults = .standard,
        key: String = "MacMixer.profileDocument"
    ) {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> [String: AppProfile] {
        guard let data = defaults.data(forKey: key) else { return [:] }

        do {
            let document = try JSONDecoder().decode(ProfileDocument.self, from: data)
            guard document.version == ProfileDocument.currentVersion else { return [:] }
            return document.profiles.reduce(into: [:]) { profiles, profile in
                // Older builds could persist duplicate entries. Keep the last
                // value instead of crashing while constructing the dictionary.
                profiles[profile.bundleID] = profile
            }
        } catch {
            return [:]
        }
    }

    public func save(_ profiles: [String: AppProfile]) throws {
        let uniqueProfiles = profiles
            .sorted { $0.key < $1.key }
            .reduce(into: [String: AppProfile]()) { result, entry in
                // Stable key order prevents old malformed duplicate records
                // from changing value randomly between launches.
                result[entry.value.bundleID] = entry.value
            }
        let document = ProfileDocument(
            profiles: uniqueProfiles.values.sorted { $0.bundleID < $1.bundleID }
        )
        let data = try JSONEncoder().encode(document)
        defaults.set(data, forKey: key)
    }

    public func update(_ profile: AppProfile) throws {
        var profiles = load()
        profiles[profile.bundleID] = profile
        try save(profiles)
    }

    public func removeAll() {
        defaults.removeObject(forKey: key)
    }
}
