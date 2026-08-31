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
    public init(text: String, seconds: Double, ending: Ending) {
        self.text = text
        self.seconds = seconds
        self.ending = ending
    }

    /// Words in the text, by whitespace.
    public var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
