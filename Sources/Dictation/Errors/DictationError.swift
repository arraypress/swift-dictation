//
//  DictationError.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Foundation

/// What can go wrong taking a dictation.
public enum DictationError: Error, LocalizedError, Sendable, Equatable {
    /// The microphone is blocked for this process.
    case microphoneDenied
    /// Typing at the cursor needs the Accessibility permission.
    case accessibilityDenied
    /// The recogniser heard nothing it could turn into words.
    case nothingHeard

    public var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "the microphone is blocked for this process — allow it in System Settings → Privacy & Security → Microphone, then run again from a fresh terminal"
        case .accessibilityDenied:
            return "typing at the cursor needs the Accessibility permission — add this terminal in System Settings → Privacy & Security → Accessibility, then restart it"
        case .nothingHeard:
            return "nothing was heard — the recogniser produced no words"
        }
    }
}
