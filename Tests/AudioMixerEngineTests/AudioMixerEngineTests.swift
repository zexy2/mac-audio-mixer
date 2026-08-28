import AudioMixerCore
import AudioMixerEngine
import XCTest

@available(macOS 14.2, *)
final class AudioMixerEngineTests: XCTestCase {
    func testStartBuildsOneTargetPerActiveAppAndUpdatesGainWithoutRebuild() {
        let processCatalog = FakeProcessCatalog(processes: [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome",
                displayName: "Google Chrome",
                isRunningOutput: true
            )
        ])
        let outputCatalog = FakeOutputCatalog(output: OutputDeviceSnapshot(
            id: 7,
            uid: "BuiltInHeadphoneOutputDevice",
            name: "Harici Kulaklık",
            sampleRate: 48_000
        ))
        let graph = FakeGraph()
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: outputCatalog,
            graph: graph
        )

        engine.start(profiles: [
            "com.google.Chrome": AppProfile(
                bundleID: "com.google.Chrome",
                volume: 0.25,
                muted: false
            )
        ])
        engine.setProfile(AppProfile(bundleID: "com.google.Chrome", volume: 0.5, muted: true))

        XCTAssertEqual(engine.state, .running)
        XCTAssertEqual(graph.startCalls.count, 1)
        XCTAssertEqual(graph.startCalls[0].targets[0].volume, 0.25)
        XCTAssertEqual(graph.updates.count, 1)
        XCTAssertEqual(graph.updates[0].0, "com.google.Chrome")
        XCTAssertEqual(graph.updates[0].1, 0.5)
        XCTAssertTrue(graph.updates[0].2)

        engine.stop()
        XCTAssertEqual(graph.stopCallCount, 1)
    }

    func testSeparateChromeInstancesCreateIndependentTargets() {
        let processCatalog = FakeProcessCatalog(processes: [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome Helper",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Work",
                applicationInstanceLabel: "Chrome-Work"
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome Helper",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Personal",
                applicationInstanceLabel: "Chrome-Personal"
            )
        ])
        let outputCatalog = FakeOutputCatalog(output: OutputDeviceSnapshot(
            id: 7,
            uid: "output",
            name: "Output",
            sampleRate: 48_000
        ))
        let graph = FakeGraph()
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: outputCatalog,
            graph: graph
        )

        engine.start(profiles: [:])

        XCTAssertEqual(graph.startCalls.count, 1)
        XCTAssertEqual(
            Set(graph.startCalls[0].targets.map(\.appID)),
            Set([
                "com.google.Chrome#instance:chrome-data:/tmp/MacMixer-Chrome-Work",
                "com.google.Chrome#instance:chrome-data:/tmp/MacMixer-Chrome-Personal"
            ])
        )
    }

    func testOutputChangeRebuildsGraph() {
        let processCatalog = FakeProcessCatalog(processes: [])
        let outputCatalog = FakeOutputCatalog(output: OutputDeviceSnapshot(
            id: 1,
            uid: "output-a",
            name: "A",
            sampleRate: 44_100
        ))
        let graph = FakeGraph()
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: outputCatalog,
            graph: graph
        )

        engine.start(profiles: [:])
        outputCatalog.output = OutputDeviceSnapshot(
            id: 2,
            uid: "output-b",
            name: "B",
            sampleRate: 48_000
        )
        engine.refresh(rebuild: false)

        XCTAssertEqual(graph.startCalls.count, 2)
        XCTAssertEqual(engine.output?.uid, "output-b")
    }

    func testGraphFailureLeavesEngineFailedAndStopsGraph() {
        let graph = FakeGraph()
        graph.startError = CoreAudioFailure(operation: "AudioDeviceStart", status: -1)
        let engine = AudioMixerEngine(
            processCatalog: FakeProcessCatalog(processes: []),
            outputCatalog: FakeOutputCatalog(output: OutputDeviceSnapshot(
                id: 1,
                uid: "output",
                name: "Output",
                sampleRate: 48_000
            )),
            graph: graph
        )

        engine.start(profiles: [:])

        XCTAssertEqual(engine.state, .failed("AudioDeviceStart failed with OSStatus -1"))
        XCTAssertEqual(graph.stopCallCount, 1)
    }

    func testSilentOutputClientIsHiddenUntilPCMActivityIsReported() {
        let processCatalog = FakeProcessCatalog(processes: [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.openai.chat",
                displayName: "ChatGPT",
                isRunningOutput: true
            )
        ])
        let graph = FakeGraph()
        graph.activeAppIDsOverride = []
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: FakeOutputCatalog(output: OutputDeviceSnapshot(
                id: 1,
                uid: "output",
                name: "Output",
                sampleRate: 48_000
            )),
            graph: graph
        )

        engine.start(profiles: [:])
        XCTAssertTrue(engine.apps.isEmpty)

        graph.activeAppIDsOverride = ["com.openai.chat"]
        engine.refresh(rebuild: false)

        XCTAssertEqual(engine.apps.map(\.displayName), ["ChatGPT"])
    }

    func testInputActiveCallRemainsVisibleWhenPCMBecomesSilent() {
        let processCatalog = FakeProcessCatalog(processes: [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "net.whatsapp.WhatsApp",
                displayName: "WhatsApp",
                isRunningOutput: true,
                isRunningInput: true
            )
        ])
        let graph = FakeGraph()
        graph.activeAppIDsOverride = ["net.whatsapp.WhatsApp"]
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: FakeOutputCatalog(output: OutputDeviceSnapshot(
                id: 1,
                uid: "output",
                name: "Output",
                sampleRate: 48_000
            )),
            graph: graph
        )

        engine.start(profiles: [:])
        XCTAssertEqual(engine.apps.map(\.displayName), ["WhatsApp"])

        // The call stays alive, but no voice/audio PCM reaches the tap.
        graph.activeAppIDsOverride = []
        engine.refresh(rebuild: false)

        XCTAssertEqual(engine.apps.map(\.displayName), ["WhatsApp"])
    }

    func testRealtimeLayoutMismatchDoesNotRetrySameGraphEveryRefresh() {
        let graph = FakeGraph()
        graph.realtimeLayoutMismatch = true
        graph.realtimeLayoutMessage = "Audio buffer layout changed; audio path restored"
        let engine = AudioMixerEngine(
            processCatalog: FakeProcessCatalog(processes: [
                AudioProcessDescriptor(
                    processObjectID: 10,
                    pid: 100,
                    bundleID: "com.google.Chrome",
                    displayName: "Google Chrome",
                    isRunningOutput: true
                )
            ]),
            outputCatalog: FakeOutputCatalog(output: OutputDeviceSnapshot(
                id: 1,
                uid: "output",
                name: "Output",
                sampleRate: 48_000
            )),
            graph: graph
        )

        engine.start(profiles: [:])
        engine.refresh(rebuild: false)

        XCTAssertEqual(engine.state, .degraded("Audio buffer layout changed; audio path restored"))
        XCTAssertEqual(graph.startCalls.count, 1)
    }

    func testTrackedTapProcessRemainsVisibleWhenOutputFlagDrops() {
        let activeProcess = AudioProcessDescriptor(
            processObjectID: 10,
            pid: 100,
            bundleID: "com.google.Chrome",
            displayName: "Google Chrome",
            isRunningOutput: true
        )
        let processCatalog = FakeProcessCatalog(processes: [activeProcess])
        let outputCatalog = FakeOutputCatalog(output: OutputDeviceSnapshot(
            id: 7,
            uid: "output",
            name: "Output",
            sampleRate: 48_000
        ))
        let graph = FakeGraph()
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: outputCatalog,
            graph: graph
        )

        engine.start(profiles: [:])
        processCatalog.processes = [AudioProcessDescriptor(
            processObjectID: 10,
            pid: 100,
            bundleID: "com.google.Chrome",
            displayName: "Google Chrome",
            isRunningOutput: false
        )]
        processCatalog.trackedProcessSnapshot = [activeProcess]

        engine.refresh(rebuild: false)

        XCTAssertEqual(engine.apps.map(\.bundleID), ["com.google.Chrome"])
        XCTAssertEqual(graph.startCalls.count, 1)
    }

    func testTransientEmptyDiscoveryDoesNotDropActiveGraphImmediately() {
        let processCatalog = FakeProcessCatalog(processes: [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome",
                displayName: "Google Chrome",
                isRunningOutput: true
            )
        ])
        let outputCatalog = FakeOutputCatalog(output: OutputDeviceSnapshot(
            id: 7,
            uid: "output",
            name: "Output",
            sampleRate: 48_000
        ))
        let graph = FakeGraph()
        let engine = AudioMixerEngine(
            processCatalog: processCatalog,
            outputCatalog: outputCatalog,
            graph: graph
        )

        engine.start(profiles: [:])
        processCatalog.processes = []

        engine.refresh(rebuild: false)
        engine.refresh(rebuild: false)

        XCTAssertEqual(engine.apps.map(\.bundleID), ["com.google.Chrome"])
        XCTAssertEqual(graph.startCalls.count, 1)

        engine.refresh(rebuild: false)

        XCTAssertTrue(engine.apps.isEmpty)
        XCTAssertEqual(graph.startCalls.count, 2)
    }
}

@available(macOS 14.2, *)
private final class FakeProcessCatalog: @unchecked Sendable, AudioProcessCatalogProviding {
    var processes: [AudioProcessDescriptor]
    var trackedProcessSnapshot: [AudioProcessDescriptor] = []

    init(processes: [AudioProcessDescriptor]) {
        self.processes = processes
    }

    func snapshot() -> [AudioProcessDescriptor] { processes }

    func snapshot(includingProcessObjectIDs: Set<UInt32>) -> [AudioProcessDescriptor] {
        processes.map { process in
            guard includingProcessObjectIDs.contains(process.processObjectID),
                  let tracked = trackedProcessSnapshot.first(where: {
                      $0.processObjectID == process.processObjectID
                  }) else {
                return process
            }
            return tracked
        }
    }
}

@available(macOS 14.2, *)
private final class FakeOutputCatalog: @unchecked Sendable, OutputDeviceCatalogProviding {
    var output: OutputDeviceSnapshot?

    init(output: OutputDeviceSnapshot?) {
        self.output = output
    }

    func current() -> OutputDeviceSnapshot? { output }
}

@available(macOS 14.2, *)
private final class FakeGraph: @unchecked Sendable, AudioGraphControlling {
    struct StartCall {
        let output: OutputDeviceSnapshot
        let targets: [TapTarget]
    }

    var startCalls: [StartCall] = []
    var updates: [(String, Float, Bool)] = []
    var stopCallCount = 0
    var startError: Error?
    var realtimeLayoutMismatch = false
    var realtimeLayoutMessage: String?
    var activeAppIDsOverride: Set<String>?
    private var runningAppIDs: Set<String> = []

    func start(output: OutputDeviceSnapshot, targets: [TapTarget]) throws {
        startCalls.append(StartCall(output: output, targets: targets))
        if let startError { throw startError }
        runningAppIDs = activeAppIDsOverride ?? Set(targets.map(\.appID))
    }

    func update(appID: String, volume: Float, muted: Bool) {
        updates.append((appID, volume, muted))
    }

    func activeAppIDs() -> Set<String> { activeAppIDsOverride ?? runningAppIDs }

    func hasRealtimeLayoutMismatch() -> Bool { realtimeLayoutMismatch }

    func realtimeLayoutMismatchDescription() -> String? { realtimeLayoutMessage }

    func stop() {
        stopCallCount += 1
        runningAppIDs.removeAll()
    }
}
