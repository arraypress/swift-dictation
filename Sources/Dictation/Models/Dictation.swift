//
//  Dictation.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Foundation

/// One taken dictation.
public struct Dictation: Sendable, Equatable {
    /// What was said, finals joined and trimmed.
    public let text: String
    /// How much audio was heard, in seconds (audio timeline, not wall clock).
    public let seconds: Double
    /// Why the take ended.
    public let ending: Ending
    /// The language the recogniser heard, as a code (`en`, `ru`) — what
    /// Whisper detected when no locale was given, else the locale's. `nil`
    /// when the engine does not say.
    public let language: String?
    /// Wall-clock seconds from the end of the take to its text: what the
    /// speaker waits after the closing quiet. Includes whatever of the
    /// model's load had not finished while they spoke.
    public let recognitionSeconds: Double?

    /// How a take comes to an end.
    public enum Ending: String, Sendable {
        /// The speaker went quiet for the configured stretch.
        case silence
        /// The maximum length was reached.
        case maxLength
        /// The caller stopped it (Ctrl-C, a button).
        case stopped
    }

    /// A dictation from its parts.
    public init(text: String, seconds: Double, ending: Ending,
                language: String? = nil, recognitionSeconds: Double? = nil) {
        self.text = text
        self.seconds = seconds
        self.ending = ending
        self.language = language
        self.recognitionSeconds = recognitionSeconds
    }

    /// Words in the text, by whitespace.
    public var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
