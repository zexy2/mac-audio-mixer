import Foundation

public struct ChromeProfile: Equatable, Sendable {
    public let directoryName: String
    public let displayName: String

    public init(directoryName: String, displayName: String) {
        self.directoryName = directoryName
        self.displayName = displayName
    }
}

public enum ChromeProfilePaths {
    public static var userDataDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    public static var instancesDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Application Support/MacMixer/Chrome Instances",
                isDirectory: true
            )
    }
}

public struct ChromeInstancePlan: Equatable, Sendable {
    public let profile: ChromeProfile
    public let sourceUserDataDirectory: URL
    public let destinationUserDataDirectory: URL

    public init(
        profile: ChromeProfile,
        sourceUserDataDirectory: URL,
        destinationRoot: URL
    ) {
        self.profile = profile
        self.sourceUserDataDirectory = sourceUserDataDirectory
        let displaySegment = Self.safePathSegment(profile.displayName)
        let directorySegment = Self.safePathSegment(profile.directoryName)
        let destinationName = "Chrome-\(displaySegment)-\(directorySegment)"
        self.destinationUserDataDirectory = destinationRoot.appendingPathComponent(destinationName)
    }

    public var sourceProfileDirectory: URL {
        sourceUserDataDirectory.appendingPathComponent(profile.directoryName)
    }

    public var sourceLocalStateURL: URL {
        sourceUserDataDirectory.appendingPathComponent("Local State")
    }

    public var launchArguments: [String] {
        [
            "--user-data-dir=\(destinationUserDataDirectory.path)",
            "--profile-directory=Default"
        ]
    }

    private static func safePathSegment(_ value: String) -> String {
        let allowed = value.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_" {
                return Character(String(scalar))
            }
            return "-"
        }
        let segment = String(allowed).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return segment.isEmpty ? "Profile" : segment
    }
}

public enum ChromeProfileError: Error, Equatable, LocalizedError, Sendable {
    case invalidLocalState(URL)
    case noActiveProfiles(URL)
    case invalidProfileDirectory(String)
    case sourceProfileMissing(URL)
    case destinationExists(URL)
    case chromeMustBeClosed
    case chromeApplicationMissing
    case copyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidLocalState(let url):
            return "Chrome Local State is invalid: \(url.path)"
        case .noActiveProfiles(let url):
            return "No active Chrome profiles found in: \(url.path)"
        case .invalidProfileDirectory(let directory):
            return "Invalid Chrome profile directory: \(directory)"
        case .sourceProfileMissing(let url):
            return "Chrome profile directory is missing: \(url.path)"
        case .destinationExists(let url):
            return "Destination already exists: \(url.path)"
        case .chromeMustBeClosed:
            return "Google Chrome must be completely closed before profile cloning."
        case .chromeApplicationMissing:
            return "Google Chrome application was not found."
        case .copyFailed(let message):
            return "Chrome profile copy failed: \(message)"
        }
    }
}

public enum ChromeProfileCatalog {
    public static func activeProfiles(from localStateURL: URL) throws -> [ChromeProfile] {
        let data = try Data(contentsOf: localStateURL)
        guard
            let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = document["profile"] as? [String: Any],
            let infoCache = profile["info_cache"] as? [String: Any]
        else {
            throw ChromeProfileError.invalidLocalState(localStateURL)
        }

        let orderedDirectories = (profile["last_active_profiles"] as? [String])
            ?? (profile["profiles_order"] as? [String])
            ?? infoCache.keys.sorted()

        var seen = Set<String>()
        let activeProfiles = orderedDirectories.compactMap { directory -> ChromeProfile? in
            guard seen.insert(directory).inserted else { return nil }
            guard isValidProfileDirectory(directory) else { return nil }
            guard let info = infoCache[directory] as? [String: Any] else { return nil }
            let name = (info["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return ChromeProfile(
                directoryName: directory,
                displayName: name?.isEmpty == false ? name! : directory
            )
        }

        guard !activeProfiles.isEmpty else {
            throw ChromeProfileError.noActiveProfiles(localStateURL)
        }
        return activeProfiles
    }

    private static func isValidProfileDirectory(_ directory: String) -> Bool {
        !directory.isEmpty &&
            directory != "." &&
            directory != ".." &&
            !directory.contains("/") &&
            !directory.contains("\\")
    }
}

public final class ChromeProfileCloner: @unchecked Sendable {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func clone(_ plan: ChromeInstancePlan) throws {
        guard fileManager.fileExists(atPath: plan.sourceProfileDirectory.path) else {
            throw ChromeProfileError.sourceProfileMissing(plan.sourceProfileDirectory)
        }
        guard fileManager.fileExists(atPath: plan.sourceLocalStateURL.path) else {
            throw ChromeProfileError.sourceProfileMissing(plan.sourceLocalStateURL)
        }
        guard !fileManager.fileExists(atPath: plan.destinationUserDataDirectory.path) else {
            throw ChromeProfileError.destinationExists(plan.destinationUserDataDirectory)
        }

        let destinationRoot = plan.destinationUserDataDirectory.deletingLastPathComponent()
        try fileManager.createDirectory(at: destinationRoot, withIntermediateDirectories: true)

        let temporaryDestination = destinationRoot.appendingPathComponent(
            ".\(plan.destinationUserDataDirectory.lastPathComponent).partial-\(UUID().uuidString)"
        )
        try fileManager.createDirectory(at: temporaryDestination, withIntermediateDirectories: true)

        do {
            try fileManager.copyItem(
                at: plan.sourceProfileDirectory,
                to: temporaryDestination.appendingPathComponent("Default")
            )
            try writeIsolatedLocalState(
                from: plan.sourceLocalStateURL,
                profile: plan.profile,
                to: temporaryDestination.appendingPathComponent("Local State")
            )
            try fileManager.moveItem(at: temporaryDestination, to: plan.destinationUserDataDirectory)
        } catch {
            try? fileManager.removeItem(at: temporaryDestination)
            if let chromeError = error as? ChromeProfileError {
                throw chromeError
            }
            throw ChromeProfileError.copyFailed(error.localizedDescription)
        }
    }

    private func writeIsolatedLocalState(
        from sourceURL: URL,
        profile selectedProfile: ChromeProfile,
        to destinationURL: URL
    ) throws {
        let data = try Data(contentsOf: sourceURL)
        guard
            var document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            var profile = document["profile"] as? [String: Any],
            let infoCache = profile["info_cache"] as? [String: Any],
            let selectedInfo = infoCache[selectedProfile.directoryName]
        else {
            throw ChromeProfileError.invalidLocalState(sourceURL)
        }

        profile["info_cache"] = ["Default": selectedInfo]
        profile["last_active_profiles"] = ["Default"]
        profile["profiles_order"] = ["Default"]
        profile["last_used"] = "Default"
        document["profile"] = profile

        let isolatedData = try JSONSerialization.data(
            withJSONObject: document,
            options: [.prettyPrinted, .sortedKeys]
        )
        try isolatedData.write(to: destinationURL, options: .atomic)
    }
}
