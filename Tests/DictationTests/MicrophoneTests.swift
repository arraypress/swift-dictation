//
//  MicrophoneTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  Real capture, gated on the permission actually being granted — a test
//  run cannot click the consent dialog, so anything else skips LOUDLY.
//

import AVFoundation
import Testing
@testable import Dictation
import SpeechTranscriber

@Suite("Microphone", .serialized)
struct MicrophoneTests {

    @Test("A short live capture yields buffers and stop() ends the stream")
    func liveCapture() async throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            print("[microphone] SKIPPED: mic permission not granted to this test runner — live capture was NOT exercised")
            return
        }
        let capture = MicrophoneCapture()
        let stream = capture.stream()
        var buffers = 0
        var frames: AVAudioFrameCount = 0
        for await input in stream {
            buffers += 1
            frames += input.buffer.frameLength
            if buffers >= 5 { capture.stop() }
        }
        #expect(buffers >= 5)  // the stream ended because stop() was called
        #expect(frames > 0)
        print("[microphone] captured \(buffers) buffers, \(frames) frames")
    }
}
