//
//  TypingChunker.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  CGEvent delivers at most a handful of UTF-16 units per keyboard event,
//  and splitting a surrogate pair between two events types garbage. The
//  chunking is pure and lives here so the rule is testable without the
//  Accessibility permission the actual typing needs.
//

/// Splits text into CGEvent-sized pieces.
enum TypingChunker {

    /// The most UTF-16 units one synthesized event carries.
    static let maxUnits = 20

    /// The text as chunks of at most ``maxUnits`` UTF-16 units, never
    /// splitting a character (so surrogate pairs stay whole).
    static func chunks(of text: String) -> [String] {
        var out: [String] = []
        var current = ""
        var units = 0
        for character in text {
            let width = character.utf16.count
            if units + width > maxUnits, !current.isEmpty {
                out.append(current)
                current = ""
                units = 0
            }
            current.append(character)
            units += width
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
