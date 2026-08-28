import CoreAudio

enum AudioFormatSupport {
    static func isSupported(_ format: AudioStreamBasicDescription) -> Bool {
        let requiredFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        let isNativeFloat = (format.mFormatFlags & requiredFlags) == requiredFlags
        let isNonInterleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let bytesPerFrame = isNonInterleaved ? 4 : 8

        return format.mFormatID == kAudioFormatLinearPCM
            && isNativeFloat
            && format.mBitsPerChannel == 32
            && format.mChannelsPerFrame == 2
            && format.mFramesPerPacket == 1
            && format.mBytesPerFrame == bytesPerFrame
            && format.mBytesPerPacket == bytesPerFrame
    }
}
