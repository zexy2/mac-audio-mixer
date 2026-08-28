import AudioMixerCore
import XCTest

final class VolumeMathTests: XCTestCase {
    func testValidateAcceptsOnlyFiniteUnitRange() throws {
        XCTAssertEqual(try VolumeMath.validate(0.0), 0.0)
        XCTAssertEqual(try VolumeMath.validate(1.0), 1.0)
        XCTAssertThrowsError(try VolumeMath.validate(.nan)) { error in
            XCTAssertEqual(error as? VolumeMathError, .nonFinite)
        }
        XCTAssertThrowsError(try VolumeMath.validate(1.1)) { error in
            XCTAssertEqual(error as? VolumeMathError, .outOfRange)
        }
    }

    func testApplyGain() {
        var samples: [Float] = [1.0, -0.5, 0.25, -0.125]
        VolumeMath.applyGain(&samples, gain: 0.5)
        XCTAssertEqual(samples, [0.5, -0.25, 0.125, -0.0625])
    }

    func testMuteProducesZeroGain() {
        XCTAssertEqual(VolumeMath.effectiveGain(volume: 1.0, muted: true), 0.0)
    }

    func testInvalidRealtimeGainIsSafe() {
        XCTAssertEqual(VolumeMath.clamped(.nan), 0.0)
        XCTAssertEqual(VolumeMath.clamped(.infinity), 0.0)
        XCTAssertEqual(VolumeMath.clamped(-1.0), 0.0)
        XCTAssertEqual(VolumeMath.clamped(2.0), 1.0)
    }

    func testStereoMixPreservesChannelOrder() {
        let source: [Float] = [1.0, 0.5, -1.0, -0.5]
        var destination = [Float](repeating: 0.0, count: source.count)

        source.withUnsafeBufferPointer { sourcePointer in
            destination.withUnsafeMutableBufferPointer { destinationPointer in
                VolumeMath.mix(
                    source: sourcePointer.baseAddress!,
                    destination: destinationPointer.baseAddress!,
                    sampleCount: source.count,
                    gain: 0.25
                )
            }
        }

        XCTAssertEqual(destination, [0.25, 0.125, -0.25, -0.125])
    }
}
