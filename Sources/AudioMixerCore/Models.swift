import Foundation

public enum MacMixerIdentity {
    public static let bundleID = "dev.zekiakgul.MacMixer"
}

public struct AppProfile: Codable, Equatable, Sendable {
    public let bundleID: String
    public var volume: Float
    public var muted: Bool

    public init(bundleID: String, volume: Float = 1.0, muted: Bool = false) {
        self.bundleID = bundleID
        self.volume = VolumeMath.clamped(volume)
        self.muted = muted
    }
}

public struct AudioProcessDescriptor: Equatable, Sendable {
    public let processObjectID: UInt32
    public let pid: Int32
    public let bundleID: String?
    public let displayName: String
    public let isRunningOutput: Bool
    public let isRunningInput: Bool
    public let applicationInstanceID: String?
    public let applicationInstanceLabel: String?

    public init(
        processObjectID: UInt32,
        pid: Int32,
        bundleID: String?,
        displayName: String,
        isRunningOutput: Bool,
        isRunningInput: Bool = false,
        applicationInstanceID: String? = nil,
        applicationInstanceLabel: String? = nil
    ) {
        self.processObjectID = processObjectID
        self.pid = pid
        self.bundleID = bundleID
        self.displayName = displayName
        self.isRunningOutput = isRunningOutput
        self.isRunningInput = isRunningInput
        self.applicationInstanceID = applicationInstanceID
        self.applicationInstanceLabel = applicationInstanceLabel
    }
}

public struct MixerApp: Identifiable, Equatable, Sendable {
    public let id: String
    public let bundleID: String
    public let displayName: String
    public let processes: [AudioProcessDescriptor]
    public let instanceID: String?
    public let instanceLabel: String?

    public var isRunningOutput: Bool {
        processes.contains(where: \.isRunningOutput)
    }

    public var isRunningInput: Bool {
        processes.contains(where: \.isRunningInput)
    }

    public init(
        bundleID: String,
        displayName: String,
        processes: [AudioProcessDescriptor],
        instanceID: String? = nil,
        instanceLabel: String? = nil
    ) {
        self.id = Self.profileID(bundleID: bundleID, instanceID: instanceID)
        self.bundleID = bundleID
        self.displayName = if let instanceLabel, !instanceLabel.isEmpty {
            "\(displayName) · \(instanceLabel)"
        } else {
            displayName
        }
        self.processes = processes
        self.instanceID = instanceID
        self.instanceLabel = instanceLabel
    }

    public static func profileID(bundleID: String, instanceID: String?) -> String {
        guard let instanceID, !instanceID.isEmpty else { return bundleID }
        return "\(bundleID)#instance:\(instanceID)"
    }
}

public enum EngineState: Equatable, Sendable {
    case stopped
    case starting
    case running
    case permissionRequired
    case degraded(String)
    case failed(String)
}

public struct ProfileDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public let version: Int
    public var profiles: [AppProfile]

    public init(version: Int = ProfileDocument.currentVersion, profiles: [AppProfile] = []) {
        self.version = version
        self.profiles = profiles
    }
}
