import AudioMixerCore
import Atomics
import Foundation

final class AtomicGain: @unchecked Sendable {
    private let volumeBits = ManagedAtomic<UInt32>(Float(1.0).bitPattern)
    private let mutedBits = ManagedAtomic<UInt32>(0)

    func set(volume: Float, muted: Bool) {
        volumeBits.store(VolumeMath.clamped(volume).bitPattern, ordering: .relaxed)
        mutedBits.store(muted ? 1 : 0, ordering: .relaxed)
    }

    func gain() -> Float {
        let volume = Float(bitPattern: volumeBits.load(ordering: .relaxed))
        let muted = mutedBits.load(ordering: .relaxed) != 0
        return VolumeMath.effectiveGain(volume: volume, muted: muted)
    }
}
