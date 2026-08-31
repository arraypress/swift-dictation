//
//  SilenceGateTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import Testing
@testable import Dictation

@Suite("Silence gate")
struct SilenceGateTests {

    private func gate(silence: Double = 1.5, max: Double = 120) -> SilenceGate {
        SilenceGate(silence: silence, maxSeconds: max, quietFloorDb: -45)
    }

    @Test("An opening pause never ends the take")
    func openingPause() {
        var g = gate()
        for _ in 0..<100 {  // 10 s of quiet before a word is said
            #expect(g.observe(levelDb: -80, duration: 0.1) == .keepListening)
        }
        #expect(!g.heardSpeech)
    }

    @Test("Quiet after speech stops at the configured stretch")
    func speechThenQuiet() {
        var g = gate()
        for _ in 0..<20 { _ = g.observe(levelDb: -20, duration: 0.1) }  // 2 s of speech
        var verdicts: [SilenceGate.Verdict] = []
        for _ in 0..<15 { verdicts.append(g.observe(levelDb: -80, duration: 0.1)) }  // 1.5 s quiet
        #expect(verdicts.dropLast().allSatisfy { $0 == .keepListening })
        #expect(verdicts.last == .stop(.silence))
    }

    @Test("A dip shorter than the stretch does not stop")
    func briefDip() {
        var g = gate()
        _ = g.observe(levelDb: -20, duration: 0.5)
        for _ in 0..<10 { _ = g.observe(levelDb: -80, duration: 0.1) }  // 1.0 s dip
        #expect(g.observe(levelDb: -20, duration: 0.1) == .keepListening)  // speech resumes
        for i in 0..<15 {  // quiet counts from zero again
            let v = g.observe(levelDb: -80, duration: 0.1)
            #expect(v == (i == 14 ? .stop(.silence) : .keepListening))
        }
    }

    @Test("Continuous speech still ends at the cap")
    func maxWithSpeech() {
        var g = gate(max: 3)
        var verdict = SilenceGate.Verdict.keepListening
        var buffers = 0
        while verdict == .keepListening, buffers < 100 {
            verdict = g.observe(levelDb: -20, duration: 0.1)
            buffers += 1
        }
        #expect(verdict == .stop(.maxLength))
        #expect(buffers == 30)
    }

    @Test("A take that never hears speech ends at the cap")
    func maxWithoutSpeech() {
        var g = gate(silence: 1.5, max: 2)
        var verdict = SilenceGate.Verdict.keepListening
        for _ in 0..<20 { verdict = g.observe(levelDb: -90, duration: 0.1) }
        #expect(verdict == .stop(.maxLength))
    }
}
