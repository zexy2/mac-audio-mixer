import Foundation

public enum VolumeMathError: Error, Equatable {
    case nonFinite
    case outOfRange
}

public enum VolumeMath {
    public static func validate(_ value: Float) throws -> Float {
        guard value.isFinite else { throw VolumeMathError.nonFinite }
        guard (0.0...1.0).contains(value) else { throw VolumeMathError.outOfRange }
        return value
    }

    public static func clamped(_ value: Float) -> Float {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    public static func effectiveGain(volume: Float, muted: Bool) -> Float {
        muted ? 0.0 : clamped(volume)
    }

    public static func applyGain(_ samples: inout [Float], gain: Float) {
        let safeGain = clamped(gain)
        for index in samples.indices {
            samples[index] *= safeGain
        }
    }

    public static func mix(
        source: UnsafePointer<Float>,
        destination: UnsafeMutablePointer<Float>,
        sampleCount: Int,
        gain: Float
    ) {
        guard sampleCount > 0 else { return }
        let safeGain = clamped(gain)
        for index in 0..<sampleCount {
            destination[index] += source[index] * safeGain
        }
    }
}
