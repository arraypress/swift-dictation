# swift-dictation

Speech-to-text at the cursor for macOS: live microphone capture recognised on-device — by Apple's `SpeechAnalyzer` as you speak, or by **Whisper** when you stop — with honest permissions, a testable silence gate, and delivery to stdout, the clipboard, or synthesized keystrokes.

```swift
import Dictation

let taken = try await DictationSession.take()   // records until 1.5 s of quiet
print(taken.text)                               // "The quick brown fox…"
TextDelivery.clipboard(taken.text)
try TextDelivery.type(taken.text)               // needs Accessibility
```

## What it does

- **Takes a dictation**: microphone → live recognition → text plus audio-timeline seconds and *why* the take ended (`silence`, `maxLength`, `stopped`).
- **Stops itself**: a silence gate on the audio timeline — quiet only counts after speech has been heard, so a thinking pause before the first word never ends the take. A hard cap (`maxSeconds`) backs it up.
- **Delivers**: `TextDelivery.clipboard(_:)` and `TextDelivery.type(_:)` — CGEvent unicode typing in surrogate-safe chunks, preflighted with `AXIsProcessTrusted`. A denial is a typed error naming the Settings switch, never a silent nothing.
- **Speaks the fleet's engines**: [swift-speech-transcriber](https://github.com/arraypress/swift-speech-transcriber)'s Apple `SpeechAnalyzer` (live text, no download, locale-driven) or Whisper (`engine: .whisperTurbo`).
- **Cohere Transcribe 2.0** (`engine: .cohereTranscribe`, or `.cohere(.cohereNano)`): heard whole when you stop, like Whisper, plus live text while you speak — the take so far is heard again about once a second (first 30 s). On four public FLEURS clips (11–27 s, en/de/es) the 2B model made 5 errors in 109 words against Whisper turbo's 7, with the same wait after you stop (about 1 s; Nano 0.4 s); live refreshes took 0.4–1.3 s (Nano 0.15–0.5 s). Debug builds, a shared GPU: noisy. 14 languages, no vocabulary biasing; the language defaults to the locale's, then this Mac's.
- **Whisper for accents**: on a Scottish test passage Whisper turbo made 5 mistakes in 75 words, Apple 12. The take is recorded, its closing silence dropped (Whisper invents "Thank you." in silence), and heard whole when you stop. The model loads *while you speak* (`WhisperTranscriber.preload`): about 8 s to load, 0.6 s to hear a short take.

## Permissions, honestly

| Doing | Needs | On refusal |
|---|---|---|
| Recording | Microphone | `DictationError.microphoneDenied`, naming System Settings → Privacy & Security → Microphone |
| Typing at the cursor | Accessibility | `DictationError.accessibilityDenied`, naming the Accessibility pane |

`DictationSession.ensureMicrophone()` asks the user if the question has never been put; it never records around a refusal.

## Options

```swift
let options = DictationOptions(
    silence: 2.0,            // stop after this much continuous quiet
    maxSeconds: 300,         // never record longer
    quietFloorDb: -45,       // below this, a buffer counts as quiet
    locale: Locale(identifier: "de-DE"),
    vocabulary: ["Driftdeck", "PaulStretch"]   // contextual biasing
)
let taken = try await DictationSession.take(options: options) { partial in
    // live, still-changing text
}
```

Every take says which language was heard (`language`: Whisper's detection when no locale is given) and how long the speaker waited after the closing quiet (`recognitionSeconds`, wall clock).

Any audio stream can stand in for the microphone — a recording replayed at speaking pace, a network feed — through the same gate and recogniser, with no permission asked:

```swift
let taken = try await DictationSession.take(from: stream, options: options, stopCapture: { feeder.stop() })
```

Pass your own `MicrophoneCapture` to be able to stop a take yourself (Ctrl-C, a button): stopping the capture ends the take as `.stopped` and the recogniser still flushes the trailing words.

## Design

The stop decision (`SilenceGate`) and the typing chunking (`TypingChunker`) are pure and tested on synthetic input; the session pipeline is tested by **replaying a spoken fixture** through the real recogniser — measured at ~7× realtime on Apple silicon. Live capture is tested only where the microphone permission is actually granted, and skips loudly where it is not.

## Requirements

- macOS 26+ (SpeechAnalyzer's floor), Apple silicon
- Swift 6.2

## License

MIT — see [LICENSE](LICENSE).
