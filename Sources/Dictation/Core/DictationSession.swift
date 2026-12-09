//
//  DictationSession.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  One take: microphone buffers stream into Apple's live recogniser (or,
//  for Whisper, into a recording heard when the take ends) while the
//  silence gate watches their levels on the audio timeline. When the
//  speaker goes quiet — or the cap is hit, or the caller stops it — the
//  capture ENDS its stream, which is what lets the recogniser flush the
//  trailing words (an unfinished stream reads as "nothing was heard").
//

import AVFoundation
import Foundation
import MLXTranscriber
import SpeechTranscriber
import WhisperTranscriber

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
        if case .apple = options.engine, !SpeechTranscriber.isAvailable {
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

    /// Takes a dictation from any stream of audio rather than the
    /// microphone — a recording replayed at speaking pace, a network feed —
    /// through the same silence gate and recogniser as ``take(options:microphone:onPartial:)``.
    ///
    /// Asks for no permission: nothing is recorded here.
    ///
    /// - Parameters:
    ///   - input: The audio, as a live tap would deliver it.
    ///   - options: Stop conditions, locale and vocabulary.
    ///   - stopCapture: Called once when the gate ends the take, so the
    ///     source can stop delivering (and know where it stopped).
    ///   - onPartial: Live text (Apple, Cohere) or status (Whisper).
    public static func take(from input: AsyncStream<AudioInput>,
                            options: DictationOptions = DictationOptions(),
                            stopCapture: @escaping @Sendable () -> Void = {},
                            onPartial: (@Sendable (String) -> Void)? = nil) async throws -> Dictation {
        if case .apple = options.engine, !SpeechTranscriber.isAvailable {
            throw TranscriptionError.unavailable
        }
        return try await run(input: input, stopCapture: stopCapture, options: options, onPartial: onPartial)
    }

    /// The pipeline behind ``take`` with the capture injectable, so a test
    /// can replay a recorded session with no microphone and no clock.
    static func run(input: AsyncStream<AudioInput>,
                    stopCapture: @escaping @Sendable () -> Void,
                    options: DictationOptions,
                    onPartial: (@Sendable (String) -> Void)?) async throws -> Dictation {
        if case .whisper(let model) = options.engine {
            return try await runWhisper(model: model, input: input, stopCapture: stopCapture,
                                        options: options, onPartial: onPartial)
        }
        if case .cohere(let model) = options.engine {
            return try await runCohere(model: model, input: input, stopCapture: stopCapture,
                                       options: options, onPartial: onPartial)
        }
        let (forwarded, feed) = AsyncStream<AudioInput>.makeStream()

        // The pump forwards buffers to the recogniser and drives the gate on
        // the audio it has seen. Stopping the capture finishes `input`, which
        // finishes `forwarded`, which lets the recogniser emit its tail.
        let pump = Task { @Sendable () -> (Double, Dictation.Ending, ContinuousClock.Instant) in
            var gate = SilenceGate(silence: options.silence,
                                   maxSeconds: options.maxSeconds,
                                   quietFloorDb: options.quietFloorDb)
            var heard: Double = 0
            var ending = Dictation.Ending.stopped
            defer { feed.finish() }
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
            return (heard, ending, ContinuousClock.now)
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
        let (seconds, ending, stoppedAt) = await pump.value
        let text = finals.filter { !$0.isEmpty }.joined(separator: " ")
        let final = text.isEmpty ? lastPartial.trimmingCharacters(in: .whitespacesAndNewlines) : text
        guard !final.isEmpty else { throw DictationError.nothingHeard }
        return Dictation(text: final, seconds: (seconds * 100).rounded() / 100, ending: ending,
                         language: options.locale?.language.languageCode?.identifier,
                         recognitionSeconds: Self.seconds(since: stoppedAt))
    }
}

extension DictationSession {

    /// Whisper's take: record until the gate trips, then recognise the
    /// recording. The model loads in parallel with the speech, so most of its
    /// several-second load is over by the time the speaker stops.
    ///
    /// `onPartial` carries status rather than words — "Listening…", then
    /// "Transcribing…" — since Whisper hears the take whole.
    static func runWhisper(model: WhisperModel,
                           input: AsyncStream<AudioInput>,
                           stopCapture: @escaping @Sendable () -> Void,
                           options: DictationOptions,
                           onPartial: (@Sendable (String) -> Void)?) async throws -> Dictation {
        let loading = Task { try await WhisperTranscriber.preload(model: model) }
        onPartial?("Listening…")

        var gate = SilenceGate(silence: options.silence,
                               maxSeconds: options.maxSeconds,
                               quietFloorDb: options.quietFloorDb)
        var buffers: [AVAudioPCMBuffer] = []
        var heard: Double = 0
        var ending = Dictation.Ending.stopped
        var spoke = false
        for await chunk in input {
            buffers.append(chunk.buffer)
            let seconds = AudioLevel.seconds(of: chunk.buffer)
            let level = AudioLevel.decibels(of: chunk.buffer)
            heard += seconds
            if level > options.quietFloorDb { spoke = true }
            if case .stop(let why) = gate.observe(levelDb: level, duration: seconds) {
                ending = why
                stopCapture()
                break
            }
        }
        guard spoke else {
            loading.cancel()
            throw DictationError.nothingHeard
        }

        // The quiet that ended the take is dropped: Whisper fills trailing
        // silence with words nobody said ("Thank you.").
        let stoppedAt = ContinuousClock.now
        let trailing = ending == .silence ? options.silence : 0
        let file = try Recording.write(buffers, droppingTrailingSeconds: trailing)
        defer { try? FileManager.default.removeItem(at: file) }

        onPartial?("Transcribing…")
        try await loading.value
        let transcript: Transcript
        do {
            transcript = try await WhisperTranscriber.transcribe(
                audioURL: file, model: model, language: options.whisperLanguage, vocabulary: options.vocabulary)
        } catch TranscriptionError.emptyTranscript {
            throw DictationError.nothingHeard
        }
        let text = transcript.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DictationError.nothingHeard }
        return Dictation(text: text, seconds: (heard * 100).rounded() / 100, ending: ending,
                         language: transcript.localeIdentifier, recognitionSeconds: seconds(since: stoppedAt))
    }

    /// Wall-clock seconds since `start`, to the millisecond.
    static func seconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        let value = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return (value * 1000).rounded() / 1000
    }
}

extension DictationSession {

    /// Cohere's take: recorded like Whisper's and heard whole when the gate
    /// trips, with the model loading while the speaker talks. While the take
    /// runs, the audio so far is heard again whenever a second more has come
    /// in and the last hearing is done, for live text (Cohere hears ten
    /// seconds in a fraction of one). The live text stops after 30 s of
    /// audio, so a long take does not keep the GPU busy; the final hearing
    /// covers it all.
    static func runCohere(model: MLXASRModel,
                          input: AsyncStream<AudioInput>,
                          stopCapture: @escaping @Sendable () -> Void,
                          options: DictationOptions,
                          onPartial: (@Sendable (String) -> Void)?) async throws -> Dictation {
        let language = options.cohereLanguage
        guard model.supports(language: language) else {
            throw TranscriptionError.localeNotSupported(language ?? "")
        }
        let loading = Task { try await MLXTranscriber.preload(model) }
        onPartial?("Listening…")

        let take = TakeSamples()
        var gate = SilenceGate(silence: options.silence,
                               maxSeconds: options.maxSeconds,
                               quietFloorDb: options.quietFloorDb)
        var heard: Double = 0
        var ending = Dictation.Ending.stopped
        var spoke = false
        var preview: Task<Void, Never>?
        let previewing = Flag()
        var previewedAt: Double = 0
        for await chunk in input {
            take.append(chunk.buffer)
            let seconds = AudioLevel.seconds(of: chunk.buffer)
            let level = AudioLevel.decibels(of: chunk.buffer)
            heard += seconds
            if level > options.quietFloorDb { spoke = true }
            if case .stop(let why) = gate.observe(levelDb: level, duration: seconds) {
                ending = why
                stopCapture()
                break
            }
            // Live text: one hearing at a time, once the model is in.
            if let onPartial, spoke, heard <= 30, heard - previewedAt >= 1, !previewing.value {
                previewedAt = heard
                previewing.value = true
                let (samples, rate) = take.snapshot()
                preview = Task {
                    defer { previewing.value = false }
                    guard (try? await loading.value) != nil,
                          let text = try? await MLXTranscriber.transcribe(
                              samples: samples, sampleRate: rate, model: model, language: language).plainText,
                          !text.isEmpty, !Task.isCancelled else { return }
                    onPartial(text)
                }
            }
        }
        preview?.cancel()
        guard spoke else {
            loading.cancel()
            throw DictationError.nothingHeard
        }

        // The quiet that ended the take is dropped: nothing to hear in it.
        let stoppedAt = ContinuousClock.now
        let trailing = ending == .silence ? options.silence : 0
        let (samples, rate) = take.snapshot(droppingTrailingSeconds: trailing)
        guard !samples.isEmpty else { throw DictationError.nothingHeard }
        onPartial?("Transcribing…")
        try await loading.value
        await preview?.value
        let transcript: Transcript
        do {
            transcript = try await MLXTranscriber.transcribe(
                samples: samples, sampleRate: rate, model: model, language: language)
        } catch TranscriptionError.emptyTranscript {
            throw DictationError.nothingHeard
        }
        let text = transcript.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DictationError.nothingHeard }
        return Dictation(text: text, seconds: (heard * 100).rounded() / 100, ending: ending,
                         language: language ?? transcript.localeIdentifier,
                         recognitionSeconds: seconds(since: stoppedAt))
    }
}

/// A take's audio as mono samples at the capture's rate, for an engine that
/// hears samples rather than a file. Locked: the live text reads it while
/// the capture loop writes.
final class TakeSamples: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var rate: Double = 16_000

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let count = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: count)
        for channel in 0..<channelCount {
            for i in 0..<count { mono[i] += channels[channel][i] }
        }
        if channelCount > 1 { for i in 0..<count { mono[i] /= Float(channelCount) } }
        lock.lock()
        rate = buffer.format.sampleRate
        samples += mono
        lock.unlock()
    }

    /// The samples so far, less the last `droppingTrailingSeconds`.
    func snapshot(droppingTrailingSeconds: Double = 0) -> ([Float], Int) {
        lock.lock()
        defer { lock.unlock() }
        let keep = max(0, samples.count - Int(droppingTrailingSeconds * rate))
        return (Array(samples.prefix(keep)), Int(rate))
    }
}

/// A locked flag.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return flag }
        set { lock.lock(); flag = newValue; lock.unlock() }
    }
}

/// The capture, carried across a `@Sendable` boundary. `MicrophoneCapture`
/// predates strict concurrency but `stop()` is thread-safe.
private struct CaptureHandle: @unchecked Sendable {
    let capture: MicrophoneCapture
}
