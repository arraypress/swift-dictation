//
//  DictationOptions.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Foundation
import MLXTranscriber
import SpeechTranscriber
import WhisperTranscriber

/// Which recogniser hears a take.
public enum DictationEngine: Sendable {
    /// Apple's SpeechAnalyzer: live text while you speak, nothing to
    /// download, but weak on regional accents.
    case apple
    /// Whisper: the take is recorded, then recognised when you stop.
    /// Far better on accents (on a Scottish test passage: 5 mistakes in 75
    /// words against Apple's 12). The model loads while you speak.
    case whisper(WhisperModel)
    /// Cohere Transcribe 2.0 on the GPU (``MLXASRModel/cohere`` or
    /// ``MLXASRModel/cohereNano``): the take is recorded and heard whole when
    /// you stop, like Whisper; while you speak, the take so far is heard
    /// again about once a second for live text. 14 languages.
    case cohere(MLXASRModel)

    /// Whisper large-v3-turbo, the accent-strong default.
    public static let whisperTurbo: DictationEngine = .whisper(.largeV3Turbo)
    /// Cohere Transcribe 2.0 (2B, 8-bit).
    public static let cohereTranscribe: DictationEngine = .cohere(.cohere)
}

/// How a dictation is taken.
public struct DictationOptions: Sendable {
    /// Stop after this much continuous quiet — measured on the audio
    /// timeline, and only once speech has actually been heard.
    public var silence: Double
    /// Never record longer than this, speech or not.
    public var maxSeconds: Double
    /// Below this level (dBFS) a buffer counts as quiet.
    public var quietFloorDb: Float
    /// The locale to recognise in; `nil` is the engine's `en-US` default.
    public var locale: Locale?
    /// Words to bias recognition toward — names, jargon, commands.
    public var vocabulary: [String]
    /// The recogniser. Apple by default, which needs no download.
    public var engine: DictationEngine

    /// Options; the defaults are what the `dictate` command uses.
    public init(silence: Double = 1.5, maxSeconds: Double = 120,
                quietFloorDb: Float = -45, locale: Locale? = nil,
                vocabulary: [String] = [], engine: DictationEngine = .apple) {
        self.silence = silence
        self.maxSeconds = maxSeconds
        self.quietFloorDb = quietFloorDb
        self.locale = locale
        self.vocabulary = vocabulary
        self.engine = engine
    }

    /// The ISO language code Whisper takes ("en"), from the locale.
    var whisperLanguage: String? {
        locale?.language.languageCode?.identifier
    }

    /// The language Cohere is told: the locale's, else this Mac's when Cohere
    /// hears it (its own detection is weak on takes under about 4 s, which
    /// dictations often are), else `nil` to let it choose.
    var cohereLanguage: String? {
        if let code = whisperLanguage { return code }
        let system = Locale.current.language.languageCode?.identifier
        return MLXASRModel.cohere.supports(language: system) ? system : nil
    }

    /// The engine's options for these.
    var transcription: TranscriptionOptions {
        var options = TranscriptionOptions()
        if let locale { options.locale = locale }
        if !vocabulary.isEmpty { options.vocabulary = vocabulary }
        return options
    }
}
