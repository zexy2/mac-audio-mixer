import AudioMixerCore
@testable import AudioMixerEngine
import CoreAudio
import XCTest

final class TapTargetTests: XCTestCase {
    func testAudioFormatSupportAcceptsInterleavedFloat32Stereo() {
        var format = AudioStreamBasicDescription()
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked
        format.mBitsPerChannel = 32
        format.mChannelsPerFrame = 2
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = 8
        format.mBytesPerPacket = 8

        XCTAssertTrue(AudioFormatSupport.isSupported(format))
    }

    func testAudioFormatSupportAcceptsNonInterleavedFloat32Stereo() {
        var format = AudioStreamBasicDescription()
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved
        format.mBitsPerChannel = 32
        format.mChannelsPerFrame = 2
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = 4
        format.mBytesPerPacket = 4

        XCTAssertTrue(AudioFormatSupport.isSupported(format))
    }

    func testAudioFormatSupportRejectsUnsupportedChannelLayout() {
        var format = AudioStreamBasicDescription()
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked
        format.mBitsPerChannel = 32
        format.mChannelsPerFrame = 6
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = 24
        format.mBytesPerPacket = 24

        XCTAssertFalse(AudioFormatSupport.isSupported(format))
    }

    func testTapTargetClampsVolume() {
        let target = TapTarget(
            appID: "com.example.App",
            processObjectIDs: [1, 2],
            volume: 2.0,
            muted: false
        )

        XCTAssertEqual(target.volume, 1.0)
        XCTAssertEqual(target.processObjectIDs, [1, 2])
    }

    func testCoreAudioFailureContainsOperationAndStatus() {
        let failure = CoreAudioFailure(operation: "AudioDeviceStart", status: -1)

        XCTAssertTrue(failure.localizedDescription.contains("AudioDeviceStart"))
        XCTAssertTrue(failure.localizedDescription.contains("-1"))
    }
}
