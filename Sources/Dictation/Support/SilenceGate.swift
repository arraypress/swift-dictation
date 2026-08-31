//
//  SilenceGate.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//
//  The stop decision, alone and testable. It runs on the AUDIO timeline —
//  seconds of samples, never the wall clock — so a test can replay a
//  session in microseconds and a slow machine cannot cut a speaker off
//  early. Quiet only counts after speech has been heard: a take that opens
//  with a thinking pause must not end before a word is said.
//

/// Decides when a take is over.
struct SilenceGate {

    /// What the gate says after each buffer.
    enum Verdict: Equatable {
        case keepListening
        case stop(Dictation.Ending)
    }

    private let silence: Double
    private let maxSeconds: Double
    private let quietFloorDb: Float

    private(set) var heardSpeech = false
    private var quietRun: Double = 0
    private var elapsed: Double = 0

    /// A gate from the options that matter to it.
    init(silence: Double, maxSeconds: Double, quietFloorDb: Float) {
        self.silence = silence
        self.maxSeconds = maxSeconds
        self.quietFloorDb = quietFloorDb
    }

    /// Observes one buffer's level and duration.
    mutating func observe(levelDb: Float, duration: Double) -> Verdict {
        elapsed += duration
        if levelDb > quietFloorDb {
            heardSpeech = true
            quietRun = 0
        } else if heardSpeech {
            quietRun += duration
            if quietRun >= silence { return .stop(.silence) }
        }
        if elapsed >= maxSeconds { return .stop(.maxLength) }
        return .keepListening
    }
}
