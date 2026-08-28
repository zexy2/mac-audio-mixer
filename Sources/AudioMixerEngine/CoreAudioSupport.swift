import AudioMixerCore
import AppKit
import CoreAudio
import Foundation

public struct CoreAudioFailure: Error, Equatable, LocalizedError, Sendable {
    public let operation: String
    public let status: OSStatus

    public init(operation: String, status: OSStatus) {
        self.operation = operation
        self.status = status
    }

    public var errorDescription: String? {
        "\(operation) failed with OSStatus \(status)"
    }
}

public struct AudioProcessDebugInfo: Equatable, Sendable {
    public let processObjectID: UInt32
    public let pid: Int32?
    public let running: Bool?
    public let runningOutput: Bool?
    public let bundleID: String?
    public let applicationBundleID: String?
    public let applicationName: String?

    public init(
        processObjectID: UInt32,
        pid: Int32?,
        running: Bool?,
        runningOutput: Bool?,
        bundleID: String?,
        applicationBundleID: String?,
        applicationName: String?
    ) {
        self.processObjectID = processObjectID
        self.pid = pid
        self.running = running
        self.runningOutput = runningOutput
        self.bundleID = bundleID
        self.applicationBundleID = applicationBundleID
        self.applicationName = applicationName
    }
}

enum CoreAudioSupport {
    static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
    }

    static func check(_ status: OSStatus, operation: String) throws {
        guard status == noErr else {
            throw CoreAudioFailure(operation: operation, status: status)
        }
    }

    static func read<T>(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress,
        value: inout T
    ) throws {
        var size = UInt32(MemoryLayout<T>.stride)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(
                objectID,
                &address,
                0,
                nil,
                &size,
                pointer
            )
        }
        try check(status, operation: "AudioObjectGetPropertyData")
    }

    static func readAudioObjectIDs(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) throws -> [AudioObjectID] {
        var size: UInt32 = 0
        var sizeAddress = address
        try check(
            AudioObjectGetPropertyDataSize(objectID, &sizeAddress, 0, nil, &size),
            operation: "AudioObjectGetPropertyDataSize"
        )

        let count = Int(size) / MemoryLayout<AudioObjectID>.stride
        var values = [AudioObjectID](repeating: 0, count: count)
        try values.withUnsafeMutableBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            try check(
                AudioObjectGetPropertyData(
                    objectID,
                    &address,
                    0,
                    nil,
                    &size,
                    baseAddress
                ),
                operation: "AudioObjectGetPropertyData"
            )
        }
        return values
    }

    static func readString(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) throws -> String {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.stride)
        try check(
            withUnsafeMutablePointer(to: &value) { pointer in
                AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
            },
            operation: "AudioObjectGetPropertyData(CFString)"
        )
        guard let value else {
            throw CoreAudioFailure(operation: "AudioObjectGetPropertyData(CFString)", status: -3)
        }
        return value.takeRetainedValue() as String
    }

    static func processObjectIDs() throws -> [AudioObjectID] {
        var address = address(selector: kAudioHardwarePropertyProcessObjectList)
        return try readAudioObjectIDs(objectID: systemObject, address: &address)
    }

    static func processPID(_ processObjectID: AudioObjectID) throws -> pid_t {
        var address = address(selector: kAudioProcessPropertyPID)
        var pid: pid_t = 0
        try read(objectID: processObjectID, address: &address, value: &pid)
        return pid
    }

    static func processParentPID(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = proc_pidinfo(
            pid,
            PROC_PIDTBSDINFO,
            0,
            &info,
            Int32(MemoryLayout<proc_bsdinfo>.stride)
        )
        guard size >= Int32(MemoryLayout<proc_bsdinfo>.stride) else { return nil }
        return info.pbi_ppid > 0 ? pid_t(info.pbi_ppid) : nil
    }

    static func processIsRunning(_ processObjectID: AudioObjectID) -> (value: Bool?, status: OSStatus?) {
        var address = address(selector: kAudioProcessPropertyIsRunning)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.stride)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(
                processObjectID,
                &address,
                0,
                nil,
                &size,
                pointer
            )
        }
        return status == noErr ? (value != 0, nil) : (nil, status)
    }

    static func processIsRunningOutput(_ processObjectID: AudioObjectID) -> (value: Bool?, status: OSStatus?) {
        var address = address(selector: kAudioProcessPropertyIsRunningOutput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.stride)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(
                processObjectID,
                &address,
                0,
                nil,
                &size,
                pointer
            )
        }
        return status == noErr ? (value != 0, nil) : (nil, status)
    }

    static func processIsRunningInput(_ processObjectID: AudioObjectID) -> (value: Bool?, status: OSStatus?) {
        var address = address(selector: kAudioProcessPropertyIsRunningInput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.stride)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(
                processObjectID,
                &address,
                0,
                nil,
                &size,
                pointer
            )
        }
        return status == noErr ? (value != 0, nil) : (nil, status)
    }

    static func processBundleID(_ processObjectID: AudioObjectID) -> String? {
        var address = address(selector: kAudioProcessPropertyBundleID)
        return try? readString(objectID: processObjectID, address: &address)
    }

    static func defaultOutputDevice() throws -> AudioObjectID {
        var address = address(selector: kAudioHardwarePropertyDefaultOutputDevice)
        var deviceID: AudioObjectID = kAudioObjectUnknown
        try read(objectID: systemObject, address: &address, value: &deviceID)
        return deviceID
    }

    static func deviceUID(_ deviceID: AudioObjectID) throws -> String {
        var address = address(selector: kAudioDevicePropertyDeviceUID)
        return try readString(objectID: deviceID, address: &address)
    }

    static func deviceName(_ deviceID: AudioObjectID) -> String {
        var address = address(selector: kAudioObjectPropertyName)
        return (try? readString(objectID: deviceID, address: &address)) ?? "Unknown Output"
    }

    static func tapUID(_ tapID: AudioObjectID) throws -> String {
        var address = address(selector: kAudioTapPropertyUID)
        return try readString(objectID: tapID, address: &address)
    }

    static func tapFormat(_ tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var address = address(selector: kAudioTapPropertyFormat)
        var format = AudioStreamBasicDescription()
        try read(objectID: tapID, address: &address, value: &format)
        return format
    }

    static func isAlive(_ deviceID: AudioObjectID) -> Bool {
        var address = address(selector: kAudioDevicePropertyDeviceIsAlive)
        var value: UInt32 = 0
        do {
            try read(objectID: deviceID, address: &address, value: &value)
            return value != 0
        } catch {
            return false
        }
    }

    static func sampleRate(_ deviceID: AudioObjectID) -> Double? {
        var address = address(selector: kAudioDevicePropertyNominalSampleRate)
        var value = Double.zero
        try? read(objectID: deviceID, address: &address, value: &value)
        return value > 0 ? value : nil
    }

    static func streamBufferCount(
        objectID: AudioObjectID,
        scope: AudioObjectPropertyScope
    ) -> Int {
        var propertyAddress = address(
            selector: kAudioDevicePropertyStreamConfiguration,
            scope: scope
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            objectID,
            &propertyAddress,
            0,
            nil,
            &size
        ) == noErr, size >= UInt32(MemoryLayout<AudioBufferList>.size) else {
            return 0
        }

        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }

        guard AudioObjectGetPropertyData(
            objectID,
            &propertyAddress,
            0,
            nil,
            &size,
            raw
        ) == noErr else {
            return 0
        }
        return Int(raw.assumingMemoryBound(to: AudioBufferList.self).pointee.mNumberBuffers)
    }
}

public final class AudioProcessCatalog: @unchecked Sendable {
    private struct ApplicationInstanceMetadata {
        let id: String
        let label: String
    }

    private let excludedPID: pid_t

    public init(excludedPID: pid_t = getpid()) {
        self.excludedPID = excludedPID
    }

    public func snapshot() -> [AudioProcessDescriptor] {
        snapshot(includingProcessObjectIDs: [])
    }

    public func snapshot(
        includingProcessObjectIDs trackedProcessObjectIDs: Set<AudioObjectID>
    ) -> [AudioProcessDescriptor] {
        guard let objectIDs = try? CoreAudioSupport.processObjectIDs() else { return [] }

        return objectIDs.compactMap { objectID in
            guard let pid = try? CoreAudioSupport.processPID(objectID), pid != excludedPID else {
                return nil
            }

            let isRunningOutput: Bool
            let outputState = CoreAudioSupport.processIsRunningOutput(objectID)
            if let value = outputState.value {
                isRunningOutput = value
            } else {
                // Some macOS/Core Audio clients do not expose piro reliably.
                // The regular running flag is a safe discovery fallback; the
                // tap itself remains the authority during graph creation.
                let runningState = CoreAudioSupport.processIsRunning(objectID)
                guard let value = runningState.value else {
                    return nil
                }
                isRunningOutput = value
            }
            // A process tap can make Core Audio report the original process as
            // not currently outputting (and sometimes not running) even while
            // it is still the source of the tap. The process object list is
            // the liveness authority here: keep a tracked object while it is
            // present, and remove it only after Core Audio removes the object.
            let isTrackedTapProcess = trackedProcessObjectIDs.contains(objectID)
            let isRunningInput = CoreAudioSupport.processIsRunningInput(objectID).value ?? false
            guard isRunningOutput || isRunningInput || isTrackedTapProcess else {
                return nil
            }

            let application = NSRunningApplication(processIdentifier: pid)
            let bundleID = application?.bundleIdentifier ?? CoreAudioSupport.processBundleID(objectID)
            guard let bundleID else {
                return nil
            }
            guard let displayName = Self.displayName(
                bundleID: bundleID,
                application: application
            ) else {
                // Core Audio can expose system/client objects without a
                // user-facing application. Do not leak a PID row into the UI.
                return nil
            }
            let instance = Self.applicationInstanceMetadata(pid: pid, bundleID: bundleID)

            return AudioProcessDescriptor(
                processObjectID: objectID,
                pid: pid,
                bundleID: bundleID,
                displayName: displayName,
                isRunningOutput: isRunningOutput || isTrackedTapProcess,
                isRunningInput: isRunningInput,
                applicationInstanceID: instance?.id,
                applicationInstanceLabel: instance?.label
            )
        }
    }

    private static func applicationInstanceMetadata(
        pid: pid_t,
        bundleID: String
    ) -> ApplicationInstanceMetadata? {
        let normalizedBundleID = normalizeBundleID(bundleID)
        guard normalizedBundleID == "com.google.Chrome" else { return nil }

        var currentPID = pid
        var visited: Set<pid_t> = []

        for _ in 0..<8 where visited.insert(currentPID).inserted {
            let application = NSRunningApplication(processIdentifier: currentPID)
            if application?.bundleIdentifier == normalizedBundleID {
                return chromeInstanceMetadata(rootPID: currentPID)
            }

            guard let parentPID = CoreAudioSupport.processParentPID(currentPID), parentPID != currentPID else {
                break
            }
            currentPID = parentPID
        }

        return nil
    }

    private static func normalizeBundleID(_ bundleID: String) -> String {
        let lowercased = bundleID.lowercased()
        guard let helperRange = lowercased.range(of: ".helper") else {
            return bundleID
        }
        return String(bundleID[..<helperRange.lowerBound])
    }

    private static func chromeInstanceMetadata(rootPID: pid_t) -> ApplicationInstanceMetadata {
        if let commandLine = processCommandLine(rootPID),
           let userDataDirectory = userDataDirectory(from: commandLine) {
            let path = URL(fileURLWithPath: userDataDirectory).standardizedFileURL.path
            let label = URL(fileURLWithPath: path).lastPathComponent.isEmpty
                ? "Custom instance"
                : URL(fileURLWithPath: path).lastPathComponent
            return ApplicationInstanceMetadata(
                id: "chrome-data:\(path)",
                label: label
            )
        }

        return ApplicationInstanceMetadata(id: "chrome-data:default", label: "Default instance")
    }

    private static func userDataDirectory(from commandLine: String) -> String? {
        let marker = "--user-data-dir="
        guard let markerRange = commandLine.range(of: marker) else { return nil }
        var value = String(commandLine[markerRange.upperBound...])
        if let nextArgument = value.range(of: " --") {
            value = String(value[..<nextArgument.lowerBound])
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func processCommandLine(_ pid: pid_t) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-ww", "-p", String(pid), "-o", "command="]
        let output = Pipe()
        task.standardOutput = output
        task.standardError = Pipe()

        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func displayName(
        bundleID: String,
        application: NSRunningApplication?
    ) -> String? {
        let parentBundleID = bundleID.components(separatedBy: ".helper").first ?? bundleID
        if parentBundleID != bundleID,
           let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: parentBundleID) {
            let name = FileManager.default.displayName(atPath: applicationURL.path)
            if !name.isEmpty {
                return name
            }
        }

        if let localizedName = application?.localizedName, !localizedName.isEmpty {
            return localizedName
        }

        if let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: parentBundleID) {
            let name = FileManager.default.displayName(atPath: applicationURL.path)
            if !name.isEmpty {
                return name
            }
        }

        return nil
    }

    public func debugSnapshot() -> [AudioProcessDebugInfo] {
        guard let objectIDs = try? CoreAudioSupport.processObjectIDs() else { return [] }

        return objectIDs.map { objectID in
            let pid = try? CoreAudioSupport.processPID(objectID)
            let application = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
            let running = CoreAudioSupport.processIsRunning(objectID).value
            let runningOutput = CoreAudioSupport.processIsRunningOutput(objectID).value

            return AudioProcessDebugInfo(
                processObjectID: objectID,
                pid: pid,
                running: running,
                runningOutput: runningOutput,
                bundleID: CoreAudioSupport.processBundleID(objectID),
                applicationBundleID: application?.bundleIdentifier,
                applicationName: application?.localizedName
            )
        }
    }
}

public struct OutputDeviceSnapshot: Equatable, Sendable {
    public let id: UInt32
    public let uid: String
    public let name: String
    public let sampleRate: Double?

    public init(id: UInt32, uid: String, name: String, sampleRate: Double?) {
        self.id = id
        self.uid = uid
        self.name = name
        self.sampleRate = sampleRate
    }
}

public protocol AudioProcessCatalogProviding: AnyObject, Sendable {
    func snapshot() -> [AudioProcessDescriptor]
    func snapshot(includingProcessObjectIDs: Set<UInt32>) -> [AudioProcessDescriptor]
}

public protocol OutputDeviceCatalogProviding: AnyObject, Sendable {
    func current() -> OutputDeviceSnapshot?
}

public extension AudioProcessCatalogProviding {
    func snapshot(includingProcessObjectIDs: Set<UInt32>) -> [AudioProcessDescriptor] {
        snapshot()
    }
}

extension AudioProcessCatalog: AudioProcessCatalogProviding {}

public final class OutputDeviceCatalog: @unchecked Sendable, OutputDeviceCatalogProviding {
    public init() {}

    public func current() -> OutputDeviceSnapshot? {
        guard let id = try? CoreAudioSupport.defaultOutputDevice(),
              let uid = try? CoreAudioSupport.deviceUID(id) else {
            return nil
        }

        return OutputDeviceSnapshot(
            id: id,
            uid: uid,
            name: CoreAudioSupport.deviceName(id),
            sampleRate: CoreAudioSupport.sampleRate(id)
        )
    }
}
