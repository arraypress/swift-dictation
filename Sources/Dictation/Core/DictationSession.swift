//
//  DictationSession.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  One take: microphone buffers stream into Apple's live recogniser while
//  the silence gate watches their levels on the audio timeline. When the
//  speaker goes quiet — or the cap is hit, or the caller stops it — the
//  capture ENDS its stream, which is what lets the recogniser flush the
//  trailing words (an unfinished stream reads as "nothing was heard").
//

import AVFoundation
import Foundation
import SpeechTranscriber

/// Takes dictations.
public enum DictationSession {

    /// Whether the microphone can be used, asking the user if undecided.
    ///
    /// - Throws: ``DictationError/microphoneDenied`` on refusal.
    public static func ensureMicrophone() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw DictationError.microphoneDenied
            }
        default:
            throw DictationError.microphoneDenied
        }
    }

    /// Records from the microphone until quiet, the cap, or the capture is
    /// stopped, and returns what was said.
    ///
    /// - Parameters:
    ///   - options: Stop conditions, locale and vocabulary.
    ///   - microphone: The capture source; pass your own to be able to
    ///     stop it (Ctrl-C, a button) — stopping the microphone ends the
    ///     take as ``Dictation/Ending/stopped``.
    ///   - onPartial: Live, still-changing text as it is recognised.
    public static func take(options: DictationOptions = DictationOptions(),
                            microphone: MicrophoneCapture = MicrophoneCapture(),
                            onPartial: (@Sendable (String) -> Void)? = nil) async throws -> Dictation {
        try await ensureMicrophone()
        guard SpeechTranscriber.isAvailable else {
            throw TranscriptionError.unavailable
        }
        // The capture type predates strict concurrency; stop() is safe to
        // call from any thread (it stops an AVAudioEngine), so the box is
        // honest, not a workaround.
        let handle = CaptureHandle(capture: microphone)
        return try await run(input: microphone.stream(),
                             stopCapture: { handle.capture.stop() },
                             options: options, onPartial: onPartial)
    }

    /// The pipeline behind ``take`` with the capture injectable, so a test
    /// can replay a recorded session with no microphone and no clock.
    static func run(input: AsyncStream<AudioInput>,
                    stopCapture: @escaping @Sendable () -> Void,
                    options: DictationOptions,
                    onPartial: (@Sendable (String) -> Void)?) async throws -> Dictation {
        let (forwarded, feed) = AsyncStream<AudioInput>.makeStream()

        // The pump forwards buffers to the recogniser and drives the gate on
        // the audio it has seen. Stopping the capture finishes `input`, which
        // finishes `forwarded`, which lets the recogniser emit its tail.
        let pump = Task { @Sendable () -> (Double, Dictation.Ending) in
            var gate = SilenceGate(silence: options.silence,
                                   maxSeconds: options.maxSeconds,
                                   quietFloorDb: options.quietFloorDb)
            var heard: Double = 0
            var ending = Dictation.Ending.stopped
            for await chunk in input {
                feed.yield(chunk)
                heard += AudioLevel.seconds(of: chunk.buffer)
                if case .stop(let why) = gate.observe(levelDb: AudioLevel.decibels(of: chunk.buffer),
                                                      duration: AudioLevel.seconds(of: chunk.buffer)) {
                    ending = why
                    stopCapture()
                    break
                }
            }
            feed.finish()
            return (heard, ending)
        }

        var finals: [String] = []
        var lastPartial = ""
        do {
            for try await event in SpeechTranscriber.transcribe(audioInput: forwarded,
                                                                options: options.transcription) {
                if event.isFinal {
                    finals.append(event.text.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    lastPartial = event.text
                    onPartial?(event.text)
                }
            }
        } catch TranscriptionError.emptyTranscript {
            // Handled below as nothingHeard, with the timing kept.
        } catch {
            // The recogniser failed outright; the microphone must not be
            // left running behind the error.
            stopCapture()
            _ = await pump.value
            throw error
        }
        let (seconds, ending) = await pump.value
        let text = finals.filter { !$0.isEmpty }.joined(separator: " ")
        let final = text.isEmpty ? lastPartial.trimmingCharacters(in: .whitespacesAndNewlines) : text
        guard !final.isEmpty else { throw DictationError.nothingHeard }
        return Dictation(text: final, seconds: (seconds * 100).rounded() / 100, ending: ending)
    }
}

/// The capture, carried across a `@Sendable` boundary. `MicrophoneCapture`
/// predates strict concurrency but `stop()` is thread-safe.
private struct CaptureHandle: @unchecked Sendable {
    let capture: MicrophoneCapture
}
