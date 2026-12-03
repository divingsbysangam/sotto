---
title: "feat: Export transcript history"
type: feat
status: completed
date: 2026-12-03
---

# Export transcript history

Give the Transcripts tab a native Export menu for saving the current list as plain text, Markdown or JSON. The task makes a second entry point on Dashboard conditional. In this checkout the Dashboard header offers Search and Import Audio or Video, and its recent list displays three rows. Ship the Transcripts control first. A future Dashboard design that includes Export can call the same exporter with the full eligible history. [Todoist task](https://app.todoist.com/app/task/transcript-export-soft-wave-dashboard-export-6hwM4J6gx2PWQHxW) · [Dashboard header and recent list](../../Sotto/Views/DashboardView.swift)

## What gets exported

Use the same ordered entries the Transcripts tab displays. With an empty search, label the menu **Export All**. With an active search, label it **Export Results**. Row selection continues to drive Copy, Details and More. Show the eligible count in the save panel, for example “Save 3 transcripts.” This makes the scope visible before the file is written. [Transcripts tab](../../Sotto/Views/TranscriptsView.swift)

Include successful entries whose current `text` contains at least one non-whitespace character. Preserve that text verbatim, including meaningful leading spaces, line breaks and Unicode. This covers imported recordings and successful retries. After Undo AI Edit or Restore AI Edit, export the version the user sees. A search can match a window title or an older text variant, so take the rows returned by the existing search instead of matching the query against the export text again. Disable Export when zero entries qualify. [History model and search](../../Sotto/Models/TranscriptionHistory.swift)

| Format | Proposed file contract |
| --- | --- |
| Plain text (`.txt`) | UTF-8 transcript bodies in list order, with two LF characters between bodies. A single transcript yields its exact text. |
| Markdown (`.md`) | A level-two UTC timestamp heading for each entry, a blank line, then its text as a literal block. Use a backtick fence longer than any run in the body, with a minimum of three, so dictated Markdown, links and HTML render as transcript text. |
| JSON (`.json`) | A versioned object with `sotto: 1`, `kind: "transcripts"` and a `transcripts` array. Each item contains only `timestamp` (ISO 8601 UTC) and `text`. Use the same timestamp representation in Markdown. |

## Implementation

1. Add a small `TranscriptExportService` under `Sotto/Services/`. Project eligible entries into immutable export records containing only timestamp and current text. Keep encoding pure and isolate the throwing atomic file write. The explicit projection keeps raw/cleaned alternates, prior versions, audio references, app and website context, window titles and failure details out of every format. The manager already presents retained history from SQLite or its legacy JSON fallback. The CLI has a separate JSON output contract with additional metadata. [Mode transfer service](../../Sotto/Services/ModeTransferService.swift) · [CLI history reader](../../SottoCLI/HistoryReader.swift)
2. Place the menu in the existing `HistoryTab` page-header action slot. Offer **Plain Text…**, **Markdown…** and **JSON…**. On format choice, snapshot the eligible rows in display order and show their count. Use the same snapshot for writing if dictation, retry or retention changes the list while the panel is open. Keep the snapshot scoped to this export and release it on completion or cancellation. [Vocabulary export menu](../../Sotto/Views/VocabularyRulesViews.swift)
3. Configure `NSSavePanel` for the chosen file type and suggest `Sotto Transcripts` with its matching extension. Let the system handle location, naming and replacement confirmation. After Save, encode and write atomically off the main thread. On Cancel, dismiss quietly. On failure, present an **Export Failed** alert with a retry instruction to choose a writable destination. Keep the list, search and selection available for retry. Keep transcript content out of logs and error messages. [Apple save panel](https://developer.apple.com/documentation/appkit/nssavepanel) · [Apple atomic writes](https://developer.apple.com/documentation/foundation/nsdata/writingoptions/atomic)
4. Add one sentence to the transcript section of the privacy guide explaining that the user controls the exported copy and history retention applies to the in-app copy. [Privacy guide](../../PRIVACY.md)

## Acceptance and verification

- [x] In `SottoTests/TranscriptExportServiceTests.swift`, use synthetic entries with distinctive values in every private field. Assert exact TXT and Markdown output and decoded JSON keys and values. Cover multiline Unicode, embedded fences, duplicate bodies, current raw/restored text, a legacy entry missing optional fields, and mixed valid, failed and blank rows.
- [x] Verify search scope with an excluded nonmatching row, a match through metadata, and a selected row among multiple results. Only eligible matches appear, in list order. Clearing search restores all eligible rows. An empty history, failed-only history and a zero-match search each disable Export.
- [x] Write all three formats to a temporary directory. Check successful replacement and a write error using an invalid destination. Run `./scripts/build.sh` and `./scripts/build.sh test` after implementation and record their outcomes.
- [x] On macOS, use synthetic history to exercise keyboard navigation, the count and filename for each format, Cancel, replacement confirmation and recovery from a failed save. Open each resulting file and verify its contents. Check that selection and search survive the flow and that the menu fits at the minimum supported window width. Record desktop checks separately from unit tests. [Existing synthetic Transcripts fixtures](../../SottoTests/RedesignVisualTests.swift)

## Verification results

The Debug build passed on Apple silicon. The Sotto suite ran 175 tests with zero failures and three skips (one optional tokenizer fixture and two opt-in visual suites). All three transcript export tests passed.

In a separate hosted macOS session, a synthetic four-row history yielded three exportable transcripts. A search yielded two, including one found by window title. With one row selected, the native save panel exported both results in list order for TXT, Markdown and JSON. The saved files matched the expected text and fields. Keyboard format selection, Cancel, replacement confirmation, a forced write error and retry were exercised. Search and selection survived the save flow. Export disabled for empty history, failed-only history and a search with zero matches. The Transcripts header fit at the supported 1000-point minimum window width.
