//
//  SessionTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  The whole pipeline with the microphone replaced by a replayed fixture:
//  spoken audio synthesised by `say`, chunked like a live tap, a silent
//  tail for the gate to trip on. This exercises the real recogniser — it
//  is skipped loudly on a machine where the engine or its model is absent.
//

import AVFoundation
import Foundation
import Testing
@testable import Dictation
import MLXTranscriber
import SpeechTranscriber

/// Thread-safe latch for asserting a @Sendable callback fired.
private final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set() { lock.lock(); flag = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}

/// Thread-safe record of the statuses a take reported.
private final class StatusLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
}

@Suite("Session pipeline", .serialized)
struct SessionTests {

    static let phrase = "the quick brown fox jumps over the lazy dog"

    /// A spoken fixture, synthesised once per test run.
    static func fixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dictation-fixture-\(ProcessInfo.processInfo.processIdentifier).wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", url.path, "--data-format=LEF32@22050", phrase]
        try say.run()
        say.waitUntilExit()
        guard say.terminationStatus == 0 else {
            throw DictationError.nothingHeard
        }
        return url
    }

    /// The fixture as a live-style stream: file buffers, then `tail` seconds
    /// of digital silence.
    static func stream(from url: URL, tail: Double) throws -> AsyncStream<AudioInput> {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        var buffers: [AVAudioPCMBuffer] = []
        while file.framePosition < file.length {
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else { break }
            try file.read(into: buf)
            if buf.frameLength == 0 { break }
            buffers.append(buf)
        }
        let tailFrames = AVAudioFrameCount(tail * format.sampleRate)
        if tailFrames > 0, let quiet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: tailFrames) {
            quiet.frameLength = tailFrames
            for ch in 0..<Int(format.channelCount) {
                quiet.floatChannelData?[ch].update(repeating: 0, count: Int(tailFrames))
            }
            buffers.append(quiet)
        }
        let (stream, cont) = AsyncStream<AudioInput>.makeStream()
        for buf in buffers { cont.yield(AudioInput(buf)) }
        cont.finish()
        return stream
    }

    @Test("A replayed take transcribes, times, and ends on silence")
    func replayedTake() async throws {
        guard SpeechTranscriber.isAvailable else {
            print("[session] SKIPPED: SpeechAnalyzer is unavailable on this machine — the pipeline was NOT exercised")
            return
        }
        let url = try Self.fixture()
        let stopped = Latch()
        let sawPartial = Latch()
        let started = Date()
        let dictation: Dictation
        do {
            dictation = try await DictationSession.run(
                input: Self.stream(from: url, tail: 4),
                stopCapture: { stopped.set() },
                options: DictationOptions(silence: 1.5, maxSeconds: 60),
                onPartial: { _ in sawPartial.set() }
            )
        } catch let error as TranscriptionError {
            print("[session] SKIPPED: engine said \(error) — likely no en-US model installed; the pipeline was NOT exercised")
            return
        }
        let wall = Date().timeIntervalSince(started)

        // The words: recognisers vary on articles, so require the rare ones.
        let lower = dictation.text.lowercased()
        #expect(lower.contains("quick"))
        #expect(lower.contains("fox"))
        #expect(lower.contains("lazy"))
        // The ending: the gate must have tripped on the silent tail and
        // stopped the capture, not run the stream dry.
        #expect(dictation.ending == .silence)
        #expect(stopped.isSet)
        // The timing: audio-timeline seconds — speech plus the ~1.5 s of
        // quiet it takes to trip, never the whole 4 s tail.
        #expect(dictation.seconds > 1)
        #expect(dictation.seconds < 10)
        print(String(format: "[session] measured: %.1f s of audio recognised in %.2f s wall (%.1fx realtime); text: \"%@\"",
                     dictation.seconds, wall, dictation.seconds / wall, dictation.text))
    }

    @Test("Whisper hears a replayed take after it ends, with status not words as partials")
    func whisperTake() async throws {
        let url = try Self.fixture()
        let stopped = Latch()
        let statuses = StatusLog()
        // Through the public stream entry point, with no locale: Whisper
        // detects the language and the take reports it.
        let dictation = try await DictationSession.take(
            from: Self.stream(from: url, tail: 4),
            options: DictationOptions(silence: 1.5, maxSeconds: 60, engine: .whisperTurbo),
            stopCapture: { stopped.set() },
            onPartial: { statuses.add($0) }
        )
        let lower = dictation.text.lowercased()
        #expect(lower.contains("quick"))
        #expect(lower.contains("fox"))
        #expect(lower.contains("lazy"))
        // The silent tail is dropped before Whisper hears it: no invented "Thank you."
        #expect(!lower.contains("thank you"))
        #expect(dictation.ending == .silence)
        #expect(stopped.isSet)
        #expect(statuses.all == ["Listening…", "Transcribing…"])
        #expect(dictation.language == "en")
        #expect((dictation.recognitionSeconds ?? -1) >= 0)
        print("[session] whisper: \"\(dictation.text)\" (\(dictation.recognitionSeconds ?? -1) s after the take)")
    }

    @Test("Cohere hears a replayed take after it ends",
          .enabled(if: MLXTranscriber.isInstalled(.cohereNano), "needs Cohere Transcribe 2.0 Nano in the HF cache"))
    func cohereTake() async throws {
        let url = try Self.fixture()
        let stopped = Latch()
        let statuses = StatusLog()
        var options = DictationOptions(silence: 1.5, maxSeconds: 60, engine: .cohere(.cohereNano))
        options.locale = Locale(identifier: "en-US")
        let dictation = try await DictationSession.run(
            input: Self.stream(from: url, tail: 4),
            stopCapture: { stopped.set() },
            options: options,
            onPartial: { statuses.add($0) }
        )
        let lower = dictation.text.lowercased()
        #expect(lower.contains("quick"))
        #expect(lower.contains("fox"))
        #expect(lower.contains("lazy"))
        #expect(dictation.ending == .silence)
        #expect(stopped.isSet)
        #expect(statuses.all.first == "Listening…")
        #expect(statuses.all.last == "Transcribing…")
        print("[session] cohere nano: \"\(dictation.text)\"")
    }

    @Test("A take's samples are mono, and the closing quiet can be left off")
    func takeSamples() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 200)!
        buffer.frameLength = 200
        buffer.floatChannelData![0].update(repeating: 0.2, count: 200)
        buffer.floatChannelData![1].update(repeating: 0.4, count: 200)
        let take = TakeSamples()
        take.append(buffer)
        let (all, rate) = take.snapshot()
        #expect(rate == 100)
        #expect(all.count == 200)
        #expect(abs(all[0] - 0.3) < 1e-6)
        #expect(take.snapshot(droppingTrailingSeconds: 1.5).0.count == 50)
    }

    @Test("Pure silence is a named refusal, not empty text")
    func silenceOnly() async throws {
        guard SpeechTranscriber.isAvailable else {
            print("[session] SKIPPED: SpeechAnalyzer unavailable")
            return
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
        let (stream, cont) = AsyncStream<AudioInput>.makeStream()
        for _ in 0..<25 {  // 2.5 s of zeros against a 2 s cap
            let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2205)!
            buf.frameLength = 2205
            buf.floatChannelData![0].update(repeating: 0, count: 2205)
            cont.yield(AudioInput(buf))
        }
        cont.finish()
        do {
            let taken = try await DictationSession.run(
                input: stream, stopCapture: {},
                options: DictationOptions(silence: 1.5, maxSeconds: 2), onPartial: nil)
            Issue.record("silence produced \"\(taken.text)\" instead of a refusal")
        } catch let error as DictationError {
            #expect(error == .nothingHeard)
        } catch let error as TranscriptionError {
            print("[session] SKIPPED: engine said \(error)")
        }
    }
}
