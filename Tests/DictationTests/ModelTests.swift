//
//  ModelTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Foundation
import Testing
@testable import Dictation
import SpeechTranscriber

@Suite("Models")
struct ModelTests {

    @Test("Word count splits on whitespace")
    func wordCount() {
        let d = Dictation(text: "one  two\nthree", seconds: 2, ending: .silence)
        #expect(d.wordCount == 3)
        #expect(Dictation(text: "", seconds: 0, ending: .stopped).wordCount == 0)
    }

    @Test("Options map onto the engine's, defaults left alone")
    func optionsMapping() {
        let plain = DictationOptions().transcription
        #expect(plain.locale.identifier(.bcp47) == "en-US")
        #expect(plain.vocabulary.isEmpty)
        let set = DictationOptions(locale: Locale(identifier: "de-DE"),
                                   vocabulary: ["Driftdeck"]).transcription
        #expect(set.locale.identifier == "de-DE")
        #expect(set.vocabulary == ["Driftdeck"])
    }
}
