//
//  TypingChunkerTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Testing
@testable import Dictation
import Foundation

@Suite("Typing chunker")
struct TypingChunkerTests {

    @Test("Plain text splits at the unit cap and reassembles exactly")
    func plain() {
        let text = String(repeating: "abcde", count: 11)  // 55 units
        let chunks = TypingChunker.chunks(of: text)
        #expect(chunks.count == 3)
        #expect(chunks.allSatisfy { $0.utf16.count <= TypingChunker.maxUnits })
        #expect(chunks.joined() == text)
    }

    @Test("Surrogate pairs are never split")
    func surrogates() {
        let text = String(repeating: "🎙️a👍", count: 12)
        let chunks = TypingChunker.chunks(of: text)
        #expect(chunks.joined() == text)
        for chunk in chunks {
            #expect(chunk.utf16.count <= TypingChunker.maxUnits)
            // A chunk that split a pair would not survive a UTF-16 round trip.
            let units = Array(chunk.utf16)
            #expect(String(utf16CodeUnits: units, count: units.count) == chunk)
        }
    }

    @Test("Empty text yields no chunks; short text yields one")
    func edges() {
        #expect(TypingChunker.chunks(of: "").isEmpty)
        #expect(TypingChunker.chunks(of: "hi") == ["hi"])
    }
}
