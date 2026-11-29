---
title: "refactor: Align cursor dot and floating dictation card with Soft Wave"
type: refactor
status: implemented
date: 2026-11-29
---

# Align cursor dot and floating dictation card with Soft Wave

## Overview

Restyle the existing cursor indicator and optional floating dictation card to match the supplied Soft Wave board. Keep their recording, processing, cancel, and paste behavior. This is a presentation pass, not a new recording mode or shortcut.

Source task: [Soft Wave: cursor dot + floating dictation card](https://app.todoist.com/app/task/soft-wave-cursor-dot-floating-dictation-card-6hwJqWC75VX87JX4). Visual reference: the user supplied `.context/attachments/dlMNaQ/Container (Sotto · Floating + Cursor · Soft Wave).png`, exported from [Figma board 22-2](https://www.figma.com/design/j6BsqXsB4HzZwoBal3RdYF?node-id=22-2). Keep the app and menu bar icons already approved by the user; the reference's icon drawings are not a request to replace them.

## Current behavior and gap

- `CursorIndicatorView` already shows a teal recording dot and a processing ring, honors Reduce Motion, and sits in a nonactivating, click-through panel (`Sotto/Views/CursorIndicatorWindow.swift`). Its generic floating-control surface and pulse need to be checked against the smaller dark glass core in the reference.
- `FloatingDictationView` already renders recording, processing, and ready-to-paste states (`Sotto/Views/FloatingDictationView.swift`). The current system-colored header and window background do not form the reference's single charcoal card with cream copy, restrained teal accents, and an inset header/reading surface.
- `FloatingDictationWindow` handles first-click buttons, dynamic size, the source display, and presentation generations (`Sotto/Views/FloatingDictationWindow.swift`). These behaviors must survive visual changes.
- `AppState` selects `.minimal`, `.dot`, or `.floating`; tracks the dot every 0.2 seconds in dot-only mode; sends processing and audio-level updates; and leaves the source app focused (`Sotto/AppState.swift:913`). The floating view's `readyToPaste` state has a countdown but no current `AppState` transition into that state. Show and verify its rendering with a synthetic model without adding an unrequested paste workflow.

## Proposed implementation

1. **Cursor dot:** Keep the 24 pt panel and existing placement math. Refine the recording core/pulse and processing ring with `SottoDesign.charcoal`, `cream`, and `accent`; use subtle glass around the core only. Keep a static, distinct state when Reduce Motion is enabled. Do not change pointer/caret discovery or per-app dot exclusions.
2. **Floating card:** Use one solid charcoal outer card with a subtle border, cream text, and the shared teal accent. Make the header an inset surface with the existing status symbol/title and Cancel button. Keep the mode line, seven-bar meter, recording hint, processing message, transcript preview, countdown, progress, and Paste Now action. Use teal for listening/meter/progress/primary Paste Now; secondary controls and metadata stay cream or muted cream. Preserve `SottoStatusPresentation`, `SottoShortcutHint`, and `CapsuleAudioMeter` where they already supply behavior.
3. **Panel sizing and interaction:** Adjust `FloatingDictationWindow` only if the new card needs a new measured minimum. Keep its nonactivating panel, first-click button support, source-screen placement, generation guards, and `isPresented`/`didPaste` checks. Do not alter actual paste targeting or output decisions.
4. **Proof:** Extend the opt-in synthetic capture matrix in `SottoTests/RedesignVisualTests.swift` to cover dark recording, processing, ready-to-paste, cursor recording, and cursor processing. Compare captures with the supplied board. Keep sample transcript text synthetic and save review screenshots under `.context/`.

## State and interaction review

| Event | Current path to preserve | Visual outcome to verify |
| --- | --- | --- |
| Start with floating style | `AppState.showRecordingUI` → `showFloatingWidget` → `FloatingDictationWindow.show(.recording)` | Charcoal recording card on the source display; source app keeps focus. |
| Audio level changes | `AppState` → `FloatingDictationWindow.updateAudioLevel` → `CapsuleAudioMeter` | Only the seven bars animate; Reduce Motion removes the animation. |
| Processing begins or status changes | `AppState.setRecordingUIProcessing` / `setProcessingStatus` → `updateState(.processing)` | Processing header and cream message remain readable when long. |
| Dot-only style | `showDotUI` → cursor `show`/`move`/`setProcessing` | Teal core or ring follows the caret, stays within the visible display, and never takes clicks. |
| Cancel / Paste Now | `FloatingDictationWindow` closures → `AppState.cancelRecording` / `performPaste` | One first click works; dismissed or stale presentations cannot paste twice. |
| Ready-to-paste model | `FloatingDictationView` countdown task and `pasteOnce` | Preview, progress, and primary action render; a stale countdown cannot fire after hide/state change. This state is not currently reached from `AppState`. |

## Acceptance criteria

- [x] Recording and processing cursor states match the reference's dark glass/teal treatment; the processing ring is visibly distinct from the recording pulse.
- [x] Floating recording, processing, and ready-to-paste states use one solid charcoal card with cream type and a single teal accent. No `#4FD1C5`, rainbow icons, or new app icon.
- [x] Long mode names, processing messages, and preview text truncate or wrap without overlapping Cancel, Paste Now, or the window edge.
- [x] Existing first-click panel and click-through dot behavior remain intact; focused lifecycle tests assert the panel flags and first-mouse support. Live cross-app focus and caret placement remain an owner acceptance check.
- [x] Reduce Motion suppresses repeated pulse/meter and state-transition motion; Reduce Transparency retains an opaque, legible fallback.
- [x] Synthetic dark captures exist for both cursor states and all three floating states, with no real transcript or clipboard contents. They were compared visually to the supplied screenshot; capture does not claim live microphone or Accessibility acceptance.
- [x] `./scripts/build.sh` and relevant overlay lifecycle tests pass. `./scripts/build-and-install.sh` installed and launched the signed local build. The synthetic overlay captures were reviewed; the installed app's live recording overlay was not invoked.

## Verification record

- 2026-11-29: Debug build succeeded; 10 overlay lifecycle tests and the opt-in visual capture test passed. The local Release install passed strict, deep signature verification under `com.sotto.app` and launched from `/Applications/Sotto.app`.
- Review captures: `.context/cursor-floating-captures/dot-listener-dark.png`, `dot-processing-dark.png`, `floating-listener-dark.png`, `floating-processing-dark.png`, `floating-ready-dark.png`, and `floating-long-status-dark.png`.
- Live acceptance remains: verify source-app focus, actual caret tracking, microphone flow, and first-click cancel in third-party apps. These were not exercised with real user content or permissions in the synthetic test run.

## Boundaries and risks

- The user's prior direction was to keep the existing app/menu bar icon, and Soft Wave is dark-only. This task changes overlay presentation only.
- Floating `readyToPaste` is currently view-model-only; wiring it into `AppState` would change paste behavior and belongs in a separate request.
- SwiftUI sizing changes can move the panel away from the source window or clip controls. Verify measured content across states and a narrow visible display.
- Synthetic captures prove rendering, not live microphone capture, actual paste focus, or caret reliability in third-party apps. Record any live acceptance separately.

## References

- `Sotto/Views/CursorIndicatorWindow.swift`
- `Sotto/Views/FloatingDictationView.swift`
- `Sotto/Views/FloatingDictationWindow.swift`
- `Sotto/Views/Components/NativeDesign.swift`
- `Sotto/Models/PanelPresentation.swift`
- `SottoTests/RedesignVisualTests.swift`
- `SottoTests/RedesignLifecycleTests.swift`
- Related completed capsule restyle: [PR #27](https://github.com/divingsbysangam/sotto/pull/27)
