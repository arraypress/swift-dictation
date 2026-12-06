//
//  RecordingTests.swift
//  Dictation
//

import AVFoundation
import Foundation
import Testing
@testable import Dictation

@Suite("Recording")
struct RecordingTests {

    static func buffer(_ frames: Int, value: Float, rate: Double = 16_000) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buf.frameLength = AVAudioFrameCount(frames)
        buf.floatChannelData![0].update(repeating: value, count: frames)
        return buf
    }

    @Test("The trailing quiet is cut, mid-buffer, and the rest is kept whole")
    func dropsTheTail() throws {
        // 1 s of signal then 2 s of quiet in 0.5 s buffers; drop 1.5 s.
        let buffers = [Self.buffer(8_000, value: 0.5), Self.buffer(8_000, value: 0.5)]
            + (0..<4).map { _ in Self.buffer(8_000, value: 0) }
        let url = try Recording.write(buffers, droppingTrailingSeconds: 1.5)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        #expect(file.length == 16_000 + 8_000)
        let read = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: read)
        #expect(read.floatChannelData![0][0] == 0.5)
        #expect(read.floatChannelData![0][15_999] == 0.5)
        #expect(read.floatChannelData![0][16_000] == 0)
        // The caller's buffers are untouched.
        #expect(buffers.last!.frameLength == 8_000)
    }

    @Test("Dropping everything is nothing heard")
    func nothingLeft() {
        #expect(throws: DictationError.self) {
            try Recording.write([Self.buffer(8_000, value: 0.5)], droppingTrailingSeconds: 1)
        }
    }
}
