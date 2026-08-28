import AudioMixerCore
import Atomics
import CoreAudio
import Darwin
import Foundation

public struct TapTarget: Equatable, Sendable {
    public let appID: String
    public let processObjectIDs: [UInt32]
    public let volume: Float
    public let muted: Bool

    public init(appID: String, processObjectIDs: [UInt32], volume: Float, muted: Bool) {
        self.appID = appID
        self.processObjectIDs = processObjectIDs
        self.volume = VolumeMath.clamped(volume)
        self.muted = muted
    }
}

private final class TapRuntime: @unchecked Sendable {
    let appID: String
    let parameters: AtomicGain
    let lastActiveCallback = ManagedAtomic<UInt32>(0)
    let tapID: AudioObjectID
    let tapUID: String
    let aggregateTapUID: String

    init(
        appID: String,
        parameters: AtomicGain,
        tapID: AudioObjectID,
        tapUID: String,
        aggregateTapUID: String
    ) {
        self.appID = appID
        self.parameters = parameters
        self.tapID = tapID
        self.tapUID = tapUID
        self.aggregateTapUID = aggregateTapUID
    }
}

private final class CallbackState: @unchecked Sendable {
    let runtimes: [TapRuntime]
    let format: AudioStreamBasicDescription
    let inputOffset: Int
    let layoutMismatch = ManagedAtomic<UInt32>(0)
    let callbackCount = ManagedAtomic<UInt32>(0)
    let inputBufferCount = ManagedAtomic<UInt32>(0)
    let outputBufferCount = ManagedAtomic<UInt32>(0)
    let inputChannelCount = ManagedAtomic<UInt32>(0)
    let outputChannelCount = ManagedAtomic<UInt32>(0)
    let inputByteCount = ManagedAtomic<UInt32>(0)
    let outputByteCount = ManagedAtomic<UInt32>(0)

    init(runtimes: [TapRuntime], format: AudioStreamBasicDescription, inputOffset: Int) {
        self.runtimes = runtimes
        self.format = format
        self.inputOffset = inputOffset
    }
}

private struct DuckPropertyState {
    let deviceID: AudioObjectID
    let scope: AudioObjectPropertyScope
    let bytes: [UInt8]
}

public protocol AudioGraphControlling: AnyObject, Sendable {
    func start(output: OutputDeviceSnapshot, targets: [TapTarget]) throws
    func update(appID: String, volume: Float, muted: Bool)
    func activeAppIDs() -> Set<String>
    func hasRealtimeLayoutMismatch() -> Bool
    func realtimeLayoutMismatchDescription() -> String?
    func stop()
}

@available(macOS 14.2, *)
public final class CoreAudioGraph: @unchecked Sendable, AudioGraphControlling {
    private static let activityPeakThreshold: Float = 0.0005
    private static let activityHoldCallbacks: UInt32 = 256
    private static let duckSelector = AudioObjectPropertySelector(0x6475636b)
    private static let unduckValues: [Float32] = [1.0, 0.0, 0.0, 0.0]

    private var aggregateDeviceID: AudioObjectID?
    private var ioProcID: AudioDeviceIOProcID?
    private var tapIDs: [AudioObjectID] = []
    private var runtimes: [TapRuntime] = []
    private var callbackState: CallbackState?
    private var unduckTimer: DispatchSourceTimer?
    private let unduckQueue = DispatchQueue(
        label: "dev.zekiakgul.MacMixer.unduck",
        qos: .utility
    )
    private var savedOutputDuckStates: [DuckPropertyState] = []

    public private(set) var isRunning = false

    public init() {}

    deinit {
        stop()
    }

    public func start(output: OutputDeviceSnapshot, targets: [TapTarget]) throws {
        stop()
        guard !targets.isEmpty else { return }

        var createdTapIDs: [AudioObjectID] = []
        var createdRuntimes: [TapRuntime] = []
        var createdAggregate: AudioObjectID?
        var createdIOProc: AudioDeviceIOProcID?

        do {
            for target in targets {
                guard !target.processObjectIDs.isEmpty else { continue }

                let description = Self.makeDescription(for: target)
                description.name = "MacMixer \(target.appID)"
                description.isPrivate = true
                description.isExclusive = false
                // The mixer must be the only playback path for a tapped app.
                // `.mutedWhenTapped` can leave the original process path audible
                // while HAL decides whether the tap is being read, which makes
                // a gain change appear ineffective. Teardown restores it.
                description.muteBehavior = .muted

                var tapID = AudioObjectID(kAudioObjectUnknown)
                try CoreAudioSupport.check(
                    AudioHardwareCreateProcessTap(description, &tapID),
                    operation: "AudioHardwareCreateProcessTap"
                )

                do {
                    let uid = try CoreAudioSupport.tapUID(tapID)
                    let format = try CoreAudioSupport.tapFormat(tapID)
                    try Self.validate(format: format)

                    let parameters = AtomicGain()
                    parameters.set(volume: target.volume, muted: target.muted)
                    createdRuntimes.append(
                        TapRuntime(
                            appID: target.appID,
                            parameters: parameters,
                            tapID: tapID,
                            tapUID: uid,
                            aggregateTapUID: description.uuid.uuidString
                        )
                    )
                    createdTapIDs.append(tapID)
                } catch {
                    AudioHardwareDestroyProcessTap(tapID)
                    throw error
                }
            }

            guard let firstRuntime = createdRuntimes.first else { return }
            let format = try CoreAudioSupport.tapFormat(firstRuntime.tapID)
            let aggregateUID = "dev.zekiakgul.MacMixer.aggregate.\(UUID().uuidString)"
            let aggregateName = "MacMixer Output \(output.name)"
            let aggregateDescription: [String: Any] = [
                kAudioAggregateDeviceNameKey as String: aggregateName,
                kAudioAggregateDeviceUIDKey as String: aggregateUID,
                kAudioAggregateDeviceIsPrivateKey as String: true,
                kAudioAggregateDeviceIsStackedKey as String: false,
                kAudioAggregateDeviceMainSubDeviceKey as String: output.uid,
                kAudioAggregateDeviceTapAutoStartKey as String: true,
                kAudioAggregateDeviceSubDeviceListKey as String: [
                    [kAudioSubDeviceUIDKey as String: output.uid]
                ],
                kAudioAggregateDeviceTapListKey as String: createdRuntimes.map { runtime in
                    [
                        kAudioSubTapUIDKey as String: runtime.aggregateTapUID,
                        kAudioSubTapDriftCompensationKey as String: true
                    ]
                }
            ]

            var aggregateID = AudioObjectID(kAudioObjectUnknown)
            try CoreAudioSupport.check(
                AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateID),
                operation: "AudioHardwareCreateAggregateDevice"
            )
            createdAggregate = aggregateID

            guard Self.waitUntilAlive(aggregateID) else {
                throw CoreAudioFailure(operation: "Aggregate device did not become alive", status: -1)
            }

            let inputBufferCount = CoreAudioSupport.streamBufferCount(
                objectID: aggregateID,
                scope: kAudioObjectPropertyScopeInput
            )
            let inputOffset = max(0, inputBufferCount - createdRuntimes.count)
            let callbackState = CallbackState(
                runtimes: createdRuntimes,
                format: format,
                inputOffset: inputOffset
            )
            var proc: AudioDeviceIOProcID?
            try CoreAudioSupport.check(
                AudioDeviceCreateIOProcIDWithBlock(
                    &proc,
                    aggregateID,
                    nil,
                    { _, inputData, _, outputData, _ in
                        Self.render(
                            inputData: inputData,
                            outputData: outputData,
                            state: callbackState
                        )
                    }
                ),
                operation: "AudioDeviceCreateIOProcIDWithBlock"
            )
            createdIOProc = proc

            try CoreAudioSupport.check(
                AudioDeviceStart(aggregateID, proc),
                operation: "AudioDeviceStart"
            )

            aggregateDeviceID = createdAggregate
            ioProcID = createdIOProc
            tapIDs = createdTapIDs
            runtimes = createdRuntimes
            self.callbackState = callbackState
            savedOutputDuckStates = Self.readDuckProperties(deviceID: output.id)
            isRunning = true
            startUnduckMaintenance(outputID: output.id, aggregateID: aggregateID)
        } catch {
            if let proc = createdIOProc, let aggregate = createdAggregate {
                AudioDeviceStop(aggregate, proc)
                AudioDeviceDestroyIOProcID(aggregate, proc)
            }
            if let aggregate = createdAggregate {
                AudioHardwareDestroyAggregateDevice(aggregate)
            }
            for tapID in createdTapIDs {
                AudioHardwareDestroyProcessTap(tapID)
            }
            throw error
        }
    }

    public func update(appID: String, volume: Float, muted: Bool) {
        guard let runtime = runtimes.first(where: { $0.appID == appID }) else { return }
        runtime.parameters.set(volume: volume, muted: muted)
    }

    public func activeAppIDs() -> Set<String> {
        guard let state = callbackState else { return [] }

        let callbackNumber = state.callbackCount.load(ordering: .relaxed)
        return Set(state.runtimes.compactMap { runtime in
            let lastActiveCallback = runtime.lastActiveCallback.load(ordering: .relaxed)
            guard lastActiveCallback != 0,
                  callbackNumber &- lastActiveCallback <= Self.activityHoldCallbacks else {
                return nil
            }
            return runtime.appID
        })
    }

    public func hasRealtimeLayoutMismatch() -> Bool {
        callbackState?.layoutMismatch.load(ordering: .relaxed) != 0
    }

    public func realtimeLayoutMismatchDescription() -> String? {
        guard let state = callbackState,
              state.layoutMismatch.load(ordering: .relaxed) != 0 else {
            return nil
        }

        let inputBuffers = state.inputBufferCount.load(ordering: .relaxed)
        let outputBuffers = state.outputBufferCount.load(ordering: .relaxed)
        let inputChannels = state.inputChannelCount.load(ordering: .relaxed)
        let outputChannels = state.outputChannelCount.load(ordering: .relaxed)
        let callbacks = state.callbackCount.load(ordering: .relaxed)
        return "Audio buffer layout changed (in \(inputBuffers) buffers/\(inputChannels) ch, offset \(state.inputOffset), out \(outputBuffers) buffers/\(outputChannels) ch, taps \(state.runtimes.count), callbacks \(callbacks)); audio path restored"
    }

    public func stop() {
        isRunning = false
        stopUnduckMaintenance()

        if let aggregate = aggregateDeviceID, let proc = ioProcID {
            AudioDeviceStop(aggregate, proc)
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }

        if let aggregate = aggregateDeviceID {
            AudioHardwareDestroyAggregateDevice(aggregate)
        }

        for tapID in tapIDs {
            AudioHardwareDestroyProcessTap(tapID)
        }

        aggregateDeviceID = nil
        ioProcID = nil
        tapIDs.removeAll(keepingCapacity: false)
        runtimes.removeAll(keepingCapacity: false)
        callbackState = nil

        for savedOutputDuckState in savedOutputDuckStates {
            Self.restoreDuckProperty(savedOutputDuckState)
        }
        savedOutputDuckStates.removeAll(keepingCapacity: false)
    }

    private static func validate(format: AudioStreamBasicDescription) throws {
        guard AudioFormatSupport.isSupported(format) else {
            throw CoreAudioFailure(operation: "Unsupported tap format", status: -2)
        }
    }

    private static func makeDescription(for target: TapTarget) -> CATapDescription {
        return CATapDescription(stereoMixdownOfProcesses: target.processObjectIDs)
    }

    private func startUnduckMaintenance(outputID: AudioObjectID, aggregateID: AudioObjectID) {
        let deviceIDs = [outputID, aggregateID]
        Self.applyUnduck(to: deviceIDs)

        let timer = DispatchSource.makeTimerSource(queue: unduckQueue)
        timer.schedule(
            deadline: .now() + 0.5,
            repeating: 0.5,
            leeway: .milliseconds(50)
        )
        timer.setEventHandler {
            Self.applyUnduck(to: deviceIDs)
        }
        timer.resume()
        unduckTimer = timer
    }

    private func stopUnduckMaintenance() {
        guard let timer = unduckTimer else { return }

        timer.setEventHandler {}
        timer.cancel()
        unduckTimer = nil
        // Do not destroy the aggregate or restore the output while a maintenance
        // write can still be in flight.
        unduckQueue.sync {}
    }

    private static func applyUnduck(to deviceIDs: [AudioObjectID]) {
        for deviceID in deviceIDs where deviceID != kAudioObjectUnknown {
            writeUnduckProperty(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)
            writeUnduckProperty(deviceID: deviceID, scope: kAudioObjectPropertyScopeGlobal)
        }
    }

    private static func readDuckProperties(deviceID: AudioObjectID) -> [DuckPropertyState] {
        [kAudioDevicePropertyScopeOutput, kAudioObjectPropertyScopeGlobal].compactMap { scope in
            readDuckProperty(deviceID: deviceID, scope: scope)
        }
    }

    private static func readDuckProperty(
        deviceID: AudioObjectID,
        scope: AudioObjectPropertyScope
    ) -> DuckPropertyState? {
        var address = AudioObjectPropertyAddress(
            mSelector: duckSelector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size > 0,
              size <= 64 else {
            return nil
        }

        var bytes = [UInt8](repeating: 0, count: Int(size))
        let status = bytes.withUnsafeMutableBytes { rawBuffer in
            AudioObjectGetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                &size,
                rawBuffer.baseAddress!
            )
        }
        guard status == noErr else { return nil }
        return DuckPropertyState(deviceID: deviceID, scope: scope, bytes: bytes)
    }

    private static func writeUnduckProperty(
        deviceID: AudioObjectID,
        scope: AudioObjectPropertyScope
    ) {
        var address = AudioObjectPropertyAddress(
            mSelector: duckSelector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return }

        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
              settable.boolValue,
              let size = duckPropertySize(deviceID: deviceID, address: address) else {
            return
        }

        if size == MemoryLayout<Float32>.stride * unduckValues.count {
            var values = unduckValues
            let valueByteCount = UInt32(MemoryLayout<Float32>.stride * values.count)
            _ = values.withUnsafeMutableBufferPointer { buffer in
                AudioObjectSetPropertyData(
                    deviceID,
                    &address,
                    0,
                    nil,
                    valueByteCount,
                    buffer.baseAddress!
                )
            }
        } else if size == MemoryLayout<UInt32>.stride {
            var value: UInt32 = 1
            _ = withUnsafeMutablePointer(to: &value) { pointer in
                AudioObjectSetPropertyData(
                    deviceID,
                    &address,
                    0,
                    nil,
                    UInt32(MemoryLayout<UInt32>.stride),
                    pointer
                )
            }
        }
    }

    private static func restoreDuckProperty(_ saved: DuckPropertyState) {
        var address = AudioObjectPropertyAddress(
            mSelector: duckSelector,
            mScope: saved.scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(saved.deviceID, &address) else { return }

        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(saved.deviceID, &address, &settable) == noErr,
              settable.boolValue else {
            return
        }

        var bytes = saved.bytes
        let byteCount = UInt32(bytes.count)
        _ = bytes.withUnsafeMutableBytes { rawBuffer in
            AudioObjectSetPropertyData(
                saved.deviceID,
                &address,
                0,
                nil,
                byteCount,
                rawBuffer.baseAddress!
            )
        }
    }

    private static func duckPropertySize(
        deviceID: AudioObjectID,
        address: AudioObjectPropertyAddress
    ) -> Int? {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr else {
            return nil
        }
        return Int(size)
    }

    private static func waitUntilAlive(_ deviceID: AudioObjectID) -> Bool {
        for _ in 0..<100 {
            if CoreAudioSupport.isAlive(deviceID) { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return false
    }

    private static func render(
        inputData: UnsafePointer<AudioBufferList>,
        outputData: UnsafeMutablePointer<AudioBufferList>,
        state: CallbackState
    ) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        let outputs = UnsafeMutableAudioBufferListPointer(outputData)
        let callbackNumber = state.callbackCount.load(ordering: .relaxed) &+ 1
        state.callbackCount.store(callbackNumber, ordering: .relaxed)

        state.inputBufferCount.store(UInt32(inputs.count), ordering: .relaxed)
        state.outputBufferCount.store(UInt32(outputs.count), ordering: .relaxed)
        var inputChannels = 0
        var outputChannels = 0
        var inputBytes = 0
        var outputBytes = 0
        for index in inputs.indices {
            inputChannels += Int(inputs[index].mNumberChannels)
            inputBytes += Int(inputs[index].mDataByteSize)
        }
        for index in outputs.indices {
            outputChannels += Int(outputs[index].mNumberChannels)
            outputBytes += Int(outputs[index].mDataByteSize)
        }
        state.inputChannelCount.store(UInt32(inputChannels), ordering: .relaxed)
        state.outputChannelCount.store(UInt32(outputChannels), ordering: .relaxed)
        state.inputByteCount.store(UInt32(inputBytes), ordering: .relaxed)
        state.outputByteCount.store(UInt32(outputBytes), ordering: .relaxed)

        for index in outputs.indices {
            if let data = outputs[index].mData {
                memset(data, 0, Int(outputs[index].mDataByteSize))
            }
        }

        guard !outputs.isEmpty,
              inputs.count >= state.inputOffset + state.runtimes.count else {
            state.layoutMismatch.store(1, ordering: .relaxed)
            return
        }

        for index in state.runtimes.indices {
            guard let peak = Self.mixInput(
                inputs[state.inputOffset + index],
                outputs: outputs,
                gain: state.runtimes[index].parameters.gain()
            ) else {
                state.layoutMismatch.store(1, ordering: .relaxed)
                return
            }

            if peak > Self.activityPeakThreshold {
                state.runtimes[index].lastActiveCallback.store(
                    callbackNumber,
                    ordering: .relaxed
                )
            }
        }
    }

    private static func mixInput(
        _ input: AudioBuffer,
        outputs: UnsafeMutableAudioBufferListPointer,
        gain: Float
    ) -> Float? {
        guard let inputData = input.mData,
              input.mNumberChannels == 1 || input.mNumberChannels == 2 else {
            return nil
        }

        let source = inputData.assumingMemoryBound(to: Float.self)
        let sourceChannels = Int(input.mNumberChannels)
        let sourceFrames = Int(input.mDataByteSize) / MemoryLayout<Float>.stride / sourceChannels

        if outputs.count == 1 {
            let outputBuffer = outputs[0]
            guard let outputData = outputBuffer.mData,
                  outputBuffer.mNumberChannels == 1 || outputBuffer.mNumberChannels == 2 else {
                return nil
            }

            let destination = outputData.assumingMemoryBound(to: Float.self)
            let destinationChannels = Int(outputBuffer.mNumberChannels)
            let destinationFrames = Int(outputBuffer.mDataByteSize) / MemoryLayout<Float>.stride / destinationChannels
            let frameCount = min(sourceFrames, destinationFrames)
            var peak: Float = 0

            for frame in 0..<frameCount {
                let leftSource = source[frame * sourceChannels]
                let rightSource = sourceChannels == 2
                    ? source[frame * sourceChannels + 1]
                    : leftSource
                let leftMagnitude = leftSource >= 0 ? leftSource : -leftSource
                let rightMagnitude = rightSource >= 0 ? rightSource : -rightSource
                peak = max(peak, leftMagnitude, rightMagnitude)

                let left = leftSource * gain
                let right = rightSource * gain
                if destinationChannels == 2 {
                    destination[frame * 2] += left
                    destination[frame * 2 + 1] += right
                } else {
                    destination[frame] += (left + right) * 0.5
                }
            }
            return peak
        }

        guard outputs.count >= 2,
              outputs[0].mNumberChannels == 1,
              outputs[1].mNumberChannels == 1,
              let leftData = outputs[0].mData,
              let rightData = outputs[1].mData else {
            return nil
        }

        let leftDestination = leftData.assumingMemoryBound(to: Float.self)
        let rightDestination = rightData.assumingMemoryBound(to: Float.self)
        let destinationFrames = min(
            Int(outputs[0].mDataByteSize),
            Int(outputs[1].mDataByteSize)
        ) / MemoryLayout<Float>.stride
        let frameCount = min(sourceFrames, destinationFrames)
        var peak: Float = 0

        for frame in 0..<frameCount {
            let leftSource = source[frame * sourceChannels]
            let rightSource = sourceChannels == 2
                ? source[frame * sourceChannels + 1]
                : leftSource
            let leftMagnitude = leftSource >= 0 ? leftSource : -leftSource
            let rightMagnitude = rightSource >= 0 ? rightSource : -rightSource
            peak = max(peak, leftMagnitude, rightMagnitude)

            leftDestination[frame] += leftSource * gain
            rightDestination[frame] += rightSource * gain
        }
        return peak
    }

}
