# Plan — Dictation (hold right ⌥, speak, text is typed)

## Goal

Hold **right ⌥** and speak, then release: the text is inserted at the cursor in any app. While you speak, the notch shows a waveform and the live transcript. Recognition runs on the Mac (no audio leaves it).

```mermaid
sequenceDiagram
    participant K as Key tap (flagsChanged)
    participant D as DictationService
    participant S as SFSpeechRecognizer (on-device)
    participant M as IslandModel
    participant A as Front app
    K->>D: right ⌥ down, held 0.35 s alone
    D->>S: start (mic buffers → request)
    D->>M: dictation = {text, level}
    S-->>M: partial results
    K->>D: right ⌥ up
    D->>S: endAudio, wait final (≤ 1.5 s)
    D->>A: pasteboard = text, post ⌘V, restore pasteboard
    D->>M: dictation = nil
```

## Decisions

| Topic | Decision |
|-------|----------|
| Key | Right ⌥ (keycode 61) held alone for 0.35 s. Any key pressed while it is held cancels, so ⌥ shortcuts and AZERTY ⌥ characters still work. Esc cancels during dictation |
| Tap | Own listen-only tap (`flagsChanged` + `keyDown`): Input Monitoring is already granted |
| Recognition | `SFSpeechRecognizer(locale: system language, fallback fr-FR)`, `requiresOnDeviceRecognition` when supported, partial results on |
| Insert | Save the pasteboard, set the text, post ⌘V (`CGEvent`, needs post-event access, asked once), restore the pasteboard after 0.6 s. The ⌘V echo is skipped during it |
| UI | `IslandMode.dictation`, which has priority over everything except permissions. It is a wide pill (notch + 56 pt) with a mic, a waveform from the input RMS level, and the last 60 characters of the transcript |
| Setting | `Feature.dictation` in "Système"; quick-setup item for mic + speech recognition |
| Permissions | Info.plist: `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription` |

## Files

- `Services/DictationService.swift` (new)
- `Views/Island/DictationView.swift` (new)
- `Model/IslandModel.swift`: mode, size, radius, state
- `Model/Settings.swift`: feature
- `Services/SystemKeysService.swift`: skip echo while inserting
- `Views/Setup/Setup.swift`: setup item
- `Core/Services.swift`: registry line
- `src/Info.plist`: usage strings

## Testing

- Build; the service starts (log `dictation: ready`).
- Permission prompts appear on first use; the setup item shows the state.
- Manual: hold right ⌥ in TextEdit, speak, release → text inserted, pasteboard unchanged.
- Holding ⌥ + a letter types the ⌥ character and starts no dictation.

## Results

- Built and installed. The service starts (`dictation: ready (hold right option)`), and idle CPU is 1.3 %.
- Not yet tested end to end: the first hold asks for microphone and speech access, and the speaking test needs the user.
- Build warning: `AVAudioInputNode.installTap` is deprecated in macOS 27 but still works. To do: move to the new tap API once it is documented.
- Language setting: Settings → Dictée → Langue ("" = Mac language, or fr-FR, en-US, en-GB, es-ES, de-DE, it-IT, pt-BR, filtered by `SFSpeechRecognizer.supportedLocales()`). Stored in `dictationLocale`; the recognizer is rebuilt when it changes; the pill shows the language code.
