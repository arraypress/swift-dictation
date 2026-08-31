//
//  TextDelivery.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  Where the words go once they exist: stdout is the caller's business;
//  the clipboard and the cursor are handled here. Typing is honest about
//  its permission — a denial is a named error, never a silent nothing.
//

import AppKit
import Foundation

/// Delivers dictated text.
public enum TextDelivery {

    /// Puts the text on the general pasteboard.
    public static func clipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Whether this process may synthesize keystrokes.
    public static var canType: Bool {
        AXIsProcessTrusted()
    }

    /// Types the text at the cursor via synthesized keyboard events.
    ///
    /// - Throws: ``DictationError/accessibilityDenied`` when the process
    ///   lacks the Accessibility permission.
    public static func type(_ text: String, delayPerChunk: UInt32 = 8_000) throws {
        guard canType else { throw DictationError.accessibilityDenied }
        let source = CGEventSource(stateID: .combinedSessionState)
        for chunk in TypingChunker.chunks(of: text) {
            let units = Array(chunk.utf16)
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { continue }
            down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            // A breath between events; some apps drop back-to-back synthesis.
            usleep(delayPerChunk)
        }
    }
}
