//
//  AudioLevelTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import AVFoundation
import Testing
@testable import Dictation

@Suite("Audio levels")
struct AudioLevelTests {

    private func buffer(amplitude: Float, frames: AVAudioFrameCount = 2205,
                        rate: Double = 22050) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        let data = buf.floatChannelData![0]
        for i in 0..<Int(frames) { data[i] = amplitude }
        return buf
    }

    @Test("A constant half-scale signal measures −6 dBFS")
    func halfScale() {
        let db = AudioLevel.decibels(of: buffer(amplitude: 0.5))
        #expect(abs(db - (-6.02)) < 0.1)
    }

    @Test("Full scale measures 0 dBFS and silence the floor")
    func extremes() {
        #expect(abs(AudioLevel.decibels(of: buffer(amplitude: 1.0))) < 0.01)
        #expect(AudioLevel.decibels(of: buffer(amplitude: 0)) == -120)
    }

    @Test("Duration is frames over sample rate")
    func duration() {
        #expect(abs(AudioLevel.seconds(of: buffer(amplitude: 0.1)) - 0.1) < 0.0001)
    }
}
