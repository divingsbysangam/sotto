---
title: "feat: Finish Soft Wave menu bar popover and status cards"
type: feat
status: implemented
date: 2026-11-30
baseline: 8f3ff5a9c20da5306d5cb8be60979858d91f6c80
repository: https://github.com/divingsbysangam/sotto
---

# Finish Soft Wave menu bar popover and status cards

## Execution result

- [x] Implemented on `soft-wave-popover-status-cards`, based on open-source `origin/main`, in the isolated development worktree.
- [x] Added scoped popover/card styling, branded Ready identity and bundled asset, teal Start/Stop, bounded scrolling, and neutral Listening guidance. Dashboard's custom header and existing action behavior remain intact.
- [x] Focused XCTest run passed: 14 presentation tests plus one visual-matrix test producing 52 PNGs. Inspected the state captures and contact sheet; no overlapping text or missing card content. Long recording/recovery popovers use the bounded scrolling viewport.
- [x] Release build, stable signing, installation and relaunch succeeded. Strict/deep signature verification passed with the unchanged `com.sotto.app` certificate requirement and audio-input entitlement. Installed UI reports the local model ready.
- [ ] Live menu-bar Start/Stop/cancel, scroll-to-final-action, recovery navigation, keyboard/VoiceOver, and automatic paste acceptance remain to be checked on the interactive desktop. Native automation exposed the main window/application menu but did not expose the status item; keyboard attempts did not produce a recording transition. No live capture/paste success is claimed.
- [x] User explicitly requested publishing the implementation and closing the Todoist task after the live-check limitations were disclosed. Those checks remain unverified; task closure does not assert that they passed. No PR or merge was requested.

Evidence is under this workspace's `.context/`: `soft-wave-tests.log`, `soft-wave-shots/`, `soft-wave-install-updated.log`, and the installed-app rollback copy `soft-wave-before-popover.app`. The captures use synthetic data; the accessibility capture uses the app's preview switch because system accessibility environment keys are read-only. The new surfaces are opaque and do not animate in every mode.

## Summary and baseline

Complete the remaining visual work for [the Todoist task](https://app.todoist.com/app/task/6hwJqWGwcxXMH8C4), using the newer open-source Sotto source selected by the user. Reference designs: [popover 21:2](https://www.figma.com/design/j6BsqXsB4HzZwoBal3RdYF?node-id=21-2) and [status cards 20:2](https://www.figma.com/design/j6BsqXsB4HzZwoBal3RdYF?node-id=20-2). Both were inspected during planning; the task has no comments.

The newer baseline already has shared readiness mapping, recovery routes, menu actions, local-engine status, the menu bar wave asset, and presentation tests. Finish these components rather than rebuilding the earlier private-archive implementation.

Remote correction is complete: `origin` fetch/push points to the open-source repository, and the former origin is retained as `private-archive`. `origin/main` was fetched and verified at the baseline above. Remote configuration is shared across the existing worktrees.

## Implementation approach

- This workspace's checked-out branch still contains the older archive tree. Create an isolated development worktree under `.context/soft-wave-popover-development`, on a new `soft-wave-popover-status-cards` branch based on `origin/main`. Do not rename/reset this workspace's branch or alter other worktrees. Transfer this plan into that worktree's `docs/plans/`. The installation snapshot under `.context/soft-wave-install/source` is reference material, not the development checkout.
- Focus changes on `MenuBarView.swift`, `LiveDictationStatusView.swift`, and `DictationPresentation.swift`; extend the shared rendering types/assets only as needed. Keep all speech, storage, shortcut, and recording behavior on the newer baseline. Do not import old-archive services or migrate personal data.
- Use the existing `SottoDesign` charcoal/card/cream/teal tokens. Add narrowly scoped popover/status-card styles rather than globally changing `sottoSurface()` and unrelated screens. Match the 320 pt popover, 14 pt padding/corner radius, 12 pt section spacing, subtle cream border, cream text, and muted cream secondary labels. The popover body is opaque card charcoal, independent of wallpaper and system appearance; artwork surrounding the Figma examples is not application UI.
- Give both Start Recording and Stop Recording a full-width teal action treatment with readable cream/white text. Preserve configured shortcut labels and disable Start while processing. Preserve the existing Start behavior for microphone/model preparation; status cards must not introduce automatic downloads or permission prompts. Use teal active meter segments and subdued inactive segments; clamp levels to the supported range.
- Preserve all existing newer-source actions in both idle and recording states: paste, copy, Scratchpad, read/stop reading, Transcripts, Open Sotto, updates, and Quit. Retain existing disabled states and popover dismissal before paste/navigation. Keep the bounded three-line transcript preview and actual source/date metadata; omit it when absent. Add normal hover/focus feedback without layout movement. Bound popover height to the available screen with scrolling when necessary.
- Add a reusable branded Ready icon using the existing approved app-icon artwork as a bundled image asset, without changing the Dock icon. Add a default-false semantic flag to `SottoStatusPresentation` identifying the actual Ready state; set it only for ready-to-dictate readiness. Rendering must not infer identity from title strings or the `.ready` tone, which also represents successful output. Show the mark at 22 pt in the compact popover header and 30 pt in standalone cards.
- Render standalone status cards at the Figma reference width of 339 pt, with flexible width for narrower containers, 18 pt horizontal/16 pt vertical padding, 14 pt corners, cream headings, muted cream detail, and teal attention glyphs/recovery links. Reuse the current renderer through an explicit default-preserving style option; apply the new card treatment through `LiveDictationStatusView` without redesigning Dashboard's existing custom header. Keep compact popover status content unboxed inside its outer surface.

## Status behavior and interfaces

- Preserve the pure `DictationPresentation.make` mapping and current precedence: active recording/processing beats stale results and readiness; idle errors/output keep applicable secondary readiness. Cover ready, microphone unavailable, model absent/unloaded/downloading/verifying/loading/failed, processing, error, and actual output outcomes. Display the effective engine name and existing progress/fallback information, never a hard-coded Whisper-only readiness claim.
- Use mode-neutral Listening detail: “Speak naturally. Use your shortcut to finish. Press Escape to cancel.” This remains accurate for hold and hands-free input without adding a new recording-mode model.
- “Review Permissions” continues to route to Settings → System; “Open Speech Settings” continues to route to Settings → Transcription. Dismiss the popover first, preserve requested routes when opening the main window, and refresh permission state through the existing read-only observation loop.
- Preserve existing successful-output wording and operation-generation safeguards. Missing Accessibility continues to allow clipboard output. Avoid duplicate readiness announcements from audio-meter updates.
- No public API, persistence schema, or migration changes. Internal additions are limited to the Ready-mark flag and scoped renderer/style configuration. Retain the current menu bar glass asset; state-dependent menu bar animation and floating-overlay redesign are outside this task.

## Acceptance and verification

- Extend existing `DictationPresentationTests`: only ready-to-dictate selects the brand mark; pasted/copied/saved outcomes do not; active states override stale feedback; all engine phases and permission routes remain correct; progress remains bounded; Listening copy works for both shortcut gestures. Keep existing late-completion tests passing.
- Extend synthetic visual captures for idle/recording/processing popovers, Ready/Listening/no-microphone/model-unloaded cards, loading/failure/output variants, empty and long transcript content, and long engine/status text. Use isolated test settings/history, never personal transcripts or the general clipboard. Capture in light/dark system appearances plus Reduce Motion/Increase Contrast/Reduce Transparency simulations. Save outputs under this workspace's `.context/` and inspect them against the two Figma references.
- Check keyboard focus order, Return/Space activation, Escape dismissal/cancellation, VoiceOver labels, disabled actions, and recovery navigation. Ensure the wave mark does not replace the accessible Ready text, and the meter does not announce every update.
- Build/test the newer worktree using its existing XcodeGen/Xcode scripts. Run focused presentation tests and visual captures before installing; do not count synthetic captures as proof of microphone capture or auto-paste.
- Run that worktree's `scripts/build-and-install.sh` with `SOTTO_BUNDLE_ID=com.sotto.app`, the existing `Sotto Self-Signed` identity, and a dedicated DerivedData path. Verify strict/deep signature, the unchanged certificate requirement, hardened runtime/audio-input entitlement, running executable path, approved installed icon, and the actual idle popover. Do not reset TCC. Exercise recording/stop/cancel and paste recovery on the interactive desktop; report any unperformed live checks explicitly.
- Keep the existing rollback bundle until the updated installation is verified. Update Todoist only after implementation and verification, not merely after producing this plan. No commit, push, or PR is required by this planning request; any later PR belongs to open-source `divingsbysangam/sotto`, base `main`.

## Assumptions and boundaries

- The user's newer-source choice supersedes the older private checkout's implementation baseline. Planning does not claim the task is already complete merely because much of it exists there.
- The task's explicit teal Start/Stop requirement wins over the reference screenshot's understated Stop row. Existing newer-source actions remain available even where a Figma variant omits them.
- No new Dashboard placement, engine types, settings models, network services, accounts, telemetry, permission resets, or Dock icon changes. Shared status-card styling is allowed; unrelated page redesign is not.
- Existing local patterns and the supplied Figma references are sufficient; general external framework research is unnecessary. No matching brainstorm or `docs/solutions/` material exists in the inspected newer source.
