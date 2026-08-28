import AudioMixerCore
import CoreAudio
import Foundation

@available(macOS 14.2, *)
public final class AudioMixerEngine: @unchecked Sendable {
    private let processCatalog: AudioProcessCatalogProviding
    private let outputCatalog: OutputDeviceCatalogProviding
    private let graph: AudioGraphControlling

    private var profiles: [String: AppProfile] = [:]
    private var lastTargetSignature: String?
    private var blockedGraphSignature: String?
    private var blockedGraphMessage: String?
    private var refreshTimer: DispatchSourceTimer?
    private var consecutiveEmptyDiscoveries = 0
    private var candidateApps: [MixerApp] = []

    public private(set) var state: EngineState = .stopped
    public private(set) var apps: [MixerApp] = []
    public private(set) var output: OutputDeviceSnapshot?

    public var onChange: (() -> Void)?

    public init(
        processCatalog: AudioProcessCatalogProviding = AudioProcessCatalog(),
        outputCatalog: OutputDeviceCatalogProviding = OutputDeviceCatalog(),
        graph: AudioGraphControlling = CoreAudioGraph()
    ) {
        self.processCatalog = processCatalog
        self.outputCatalog = outputCatalog
        self.graph = graph
    }

    deinit {
        stop()
    }

    public func start(profiles: [String: AppProfile]) {
        self.profiles = profiles
        consecutiveEmptyDiscoveries = 0
        blockedGraphSignature = nil
        blockedGraphMessage = nil
        state = .starting
        refresh(rebuild: true)

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            self?.refresh(rebuild: false)
        }
        timer.resume()
        refreshTimer = timer
    }

    public func stop() {
        refreshTimer?.setEventHandler {}
        refreshTimer?.cancel()
        refreshTimer = nil
        graph.stop()
        lastTargetSignature = nil
        blockedGraphSignature = nil
        blockedGraphMessage = nil
        consecutiveEmptyDiscoveries = 0
        output = nil
        state = .stopped
        onChange?()
    }

    public func setProfile(_ profile: AppProfile) {
        profiles[profile.bundleID] = profile
        graph.update(appID: profile.bundleID, volume: profile.volume, muted: profile.muted)
        // Gain/mute changes do not change app discovery, output, or engine
        // state. Avoid notifying the UI here: menu-bar slider updates can be
        // continuous, and the discovery callback would interrupt dragging.
    }

    public func profile(for appID: String) -> AppProfile {
        if let profile = profiles[appID] {
            return profile
        }

        if let separator = appID.range(of: "#instance:") {
            let bundleID = String(appID[..<separator.lowerBound])
            if let profile = profiles[bundleID] {
                return AppProfile(bundleID: appID, volume: profile.volume, muted: profile.muted)
            }
        }

        return AppProfile(bundleID: appID)
    }

    public func discover() {
        candidateApps = ProcessGrouping.group(
            processCatalog.snapshot(),
            excludedPIDs: [getpid()],
            excludedBundleIDs: [MacMixerIdentity.bundleID]
        )
        apps = candidateApps
        output = outputCatalog.current()
        onChange?()
    }

    public func refresh(rebuild: Bool) {
        let trackedProcessObjectIDs = Set(
            candidateApps.flatMap { $0.processes.map(\.processObjectID) }
        )
        let discovered = processCatalog.snapshot(
            includingProcessObjectIDs: trackedProcessObjectIDs
        )
        let discoveredApps = ProcessGrouping.group(
            discovered,
            excludedPIDs: [getpid()],
            excludedBundleIDs: [MacMixerIdentity.bundleID]
        )
        if discoveredApps.isEmpty, !candidateApps.isEmpty, lastTargetSignature != nil {
            consecutiveEmptyDiscoveries += 1
            if consecutiveEmptyDiscoveries >= 3 {
                candidateApps = discoveredApps
                consecutiveEmptyDiscoveries = 0
            }
        } else {
            candidateApps = discoveredApps
            consecutiveEmptyDiscoveries = 0
        }
        let currentOutput = outputCatalog.current()
        let targets = candidateApps.map { app in
            let profile = profile(for: app.id)
            return TapTarget(
                appID: app.id,
                processObjectIDs: app.processes.map(\.processObjectID),
                volume: profile.volume,
                muted: profile.muted
            )
        }
        let signature = Self.signature(output: currentOutput, targets: targets)
        let needsRebuild = rebuild || signature != lastTargetSignature

        output = currentOutput
        guard let currentOutput else {
            graph.stop()
            apps = candidateApps
            state = .failed("No default output device")
            lastTargetSignature = nil
            onChange?()
            return
        }

        if !rebuild, blockedGraphSignature == signature {
            apps = candidateApps
            state = .degraded(
                blockedGraphMessage ?? "Audio buffer layout changed; audio path restored"
            )
            onChange?()
            return
        }

        if needsRebuild {
            do {
                try graph.start(output: currentOutput, targets: targets)
                lastTargetSignature = signature
                blockedGraphSignature = nil
                blockedGraphMessage = nil
                state = .running
            } catch let error as CoreAudioFailure {
                graph.stop()
                lastTargetSignature = nil
                state = .failed(error.localizedDescription)
            } catch {
                graph.stop()
                lastTargetSignature = nil
                state = .failed(error.localizedDescription)
            }
        } else if graph.hasRealtimeLayoutMismatch() {
            let diagnostic = graph.realtimeLayoutMismatchDescription()
            graph.stop()
            lastTargetSignature = nil
            blockedGraphSignature = signature
            blockedGraphMessage = diagnostic ?? "Audio buffer layout changed; audio path restored"
            state = .degraded(blockedGraphMessage!)
        } else {
            state = .running
        }

        apps = visibleApps(from: candidateApps)
        onChange?()
    }

    private func visibleApps(from candidates: [MixerApp]) -> [MixerApp] {
        guard case .running = state else { return candidates }

        let activeIDs = graph.activeAppIDs()
        return candidates.filter {
            // A voice call can produce no output PCM while its microphone
            // session remains active. Keep its row and profile visible until
            // Core Audio reports that input session as inactive.
            activeIDs.contains($0.id) || $0.isRunningInput
        }
    }

    private static func signature(output: OutputDeviceSnapshot?, targets: [TapTarget]) -> String {
        let outputPart = output.map { "\($0.uid):\($0.id)" } ?? "none"
        let targetPart = targets
            .sorted { $0.appID < $1.appID }
            .map { target in
                "\(target.appID)=\(target.processObjectIDs.sorted().map(String.init).joined(separator: ","))"
            }
            .joined(separator: "|")
        return "\(outputPart)#\(targetPart)"
    }
}
