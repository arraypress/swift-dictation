//
//  DeliveryTests.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import AppKit
import Testing
@testable import Dictation

@Suite("Delivery", .serialized)
struct DeliveryTests {

    @Test("Clipboard round-trips text, restoring what was there")
    func clipboard() {
        let previous = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let previous { NSPasteboard.general.setString(previous, forType: .string) }
        }
        TextDelivery.clipboard("dictation clipboard test 🎙️")
        #expect(NSPasteboard.general.string(forType: .string) == "dictation clipboard test 🎙️")
    }

    @Test("Typing without the permission is a named refusal, not silence")
    func typingPreflight() throws {
        if TextDelivery.canType {
            // Trusted terminal: typing would land in whatever window has
            // focus mid-test, so the permission check IS the test here.
            print("[delivery] Accessibility is granted; skipping the denial path (cannot un-grant in a test)")
        } else {
            #expect(throws: DictationError.accessibilityDenied) {
                try TextDelivery.type("never typed")
            }
        }
    }
}
