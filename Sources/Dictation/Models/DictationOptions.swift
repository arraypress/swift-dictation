//
//  DictationOptions.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Foundation
import SpeechTranscriber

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

    /// Options; the defaults are what the `dictate` command uses.
    public init(silence: Double = 1.5, maxSeconds: Double = 120,
                quietFloorDb: Float = -45, locale: Locale? = nil,
                vocabulary: [String] = []) {
        self.silence = silence
        self.maxSeconds = maxSeconds
        self.quietFloorDb = quietFloorDb
        self.locale = locale
        self.vocabulary = vocabulary
    }

    /// The engine's options for these.
    var transcription: TranscriptionOptions {
        var options = TranscriptionOptions()
        if let locale { options.locale = locale }
        if !vocabulary.isEmpty { options.vocabulary = vocabulary }
        return options
    }
}
