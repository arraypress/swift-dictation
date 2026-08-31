//
//  AudioLevel.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import AVFoundation

/// Levels of captured buffers.
enum AudioLevel {

    /// The buffer's RMS level in dBFS; `-120` for silence or no samples.
    static func decibels(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return -120 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = data[channel]
            for i in 0..<n { sum += samples[i] * samples[i] }
        }
        let mean = sum / Float(n * Int(buffer.format.channelCount))
        guard mean > 0 else { return -120 }
        return max(-120, 10 * log10(mean))
    }

    /// The buffer's duration in seconds of audio.
    static func seconds(of buffer: AVAudioPCMBuffer) -> Double {
        buffer.format.sampleRate > 0 ? Double(buffer.frameLength) / buffer.format.sampleRate : 0
    }
}
