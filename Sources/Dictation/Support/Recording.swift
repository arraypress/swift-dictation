//
//  Recording.swift
//  Dictation
//
//  Created by David Sherlock on 2026.
//

import AVFoundation
import Foundation

/// A take's buffers written to a temporary file for an engine that hears a
/// recording rather than a stream.
enum Recording {

    /// Writes `buffers` to a temporary CAF, leaving off the last
    /// `droppingTrailingSeconds` of audio.
    ///
    /// - Throws: ``DictationError/nothingHeard`` when nothing is left.
    static func write(_ buffers: [AVAudioPCMBuffer], droppingTrailingSeconds: Double) throws -> URL {
        guard let format = buffers.first?.format else { throw DictationError.nothingHeard }
        let total = buffers.reduce(0) { $0 + Int($1.frameLength) }
        let keep = max(0, total - Int(droppingTrailingSeconds * format.sampleRate))
        guard keep > 0 else { throw DictationError.nothingHeard }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dictation-\(UUID().uuidString).caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                   commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        var remaining = keep
        for buffer in buffers where remaining > 0 {
            let frames = min(Int(buffer.frameLength), remaining)
            if frames < Int(buffer.frameLength) {
                // The last buffer kept is cut short; written through a copy so
                // the caller's buffer is left as it was.
                guard let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { break }
                part.frameLength = AVAudioFrameCount(frames)
                for ch in 0..<Int(format.channelCount) {
                    if let src = buffer.floatChannelData?[ch], let dst = part.floatChannelData?[ch] {
                        dst.update(from: src, count: frames)
                    }
                }
                try file.write(from: part)
            } else {
                try file.write(from: buffer)
            }
            remaining -= frames
        }
        return url
    }
}
