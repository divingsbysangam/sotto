---
title: Typed Vocabulary Words - Plan
type: refactor
date: 2026-12-02
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Typed Vocabulary Words - Plan

Source: [Todoist — Typed vocab words (replace CSV `customVocabulary`)](https://app.todoist.com/app/task/typed-vocab-words-replace-csv-custom-vocabulary-6hwM4HRCmxhffWjW). The task has no comments. On approval, save this plan to `docs/plans/2026-12-02-001-refactor-typed-vocab-words-plan.md` as the repo copy.

## Goal Capsule

- **Objective:** Each Vocabulary word is its own item with an identity that persists across launches. The Soft Wave Words chips can then be animated, selected, or edited one at a time. Every word an existing user already has carries over on upgrade, and dictation keeps recognizing and spelling them as before.
- **Means:** A `VocabWord` model next to `TextReplacement`/`TextSnippet`, stored as JSON like replacements, plus a one-time migration from the comma string (KTD1, KTD2).
- **Authority:** This plan's Product Contract, then KTDs, then existing repo conventions (`AGENTS.md`).
- **Stop conditions:** Stop and ask if the migration could lose or reorder words. Also stop if a consumer turns out to need anything other than a plain `[String]` (for example, the speech helper's IPC contract).
- **Execution profile:** One PR against `main`, then run `./scripts/build-and-install.sh` so the user can test the installed app.

## Product Contract

### Summary

Replace the comma-joined `customVocabulary` string with a typed, id-bearing word list. Migrate existing words once and move every reader and writer onto the new storage. Recognition, import/export format, and visible behavior stay the same.

### Problem Frame

Replacements and snippets are already typed lists with UUIDs (`Sotto/Models/VocabularyRules.swift`). Words are still one `"a, b, c"` string in `UserDefaults` (`AppSettings.customVocabulary`) that gets re-split on every read. The Words tab chips use the word text as their SwiftUI identity (`ForEach(vocabularyList, id: \.self)`), so a chip has no identity of its own. Soft Wave chip work needs that identity for animation, selection, and future in-place edits. Existing installs hold real user words in the old string, so the change has to migrate them without loss.

### Requirements

- **R1.** Words are stored as a typed list where each word has a stable id that survives relaunch, matching the `TextReplacement` pattern.
- **R2.** On first launch after upgrade, all words in the legacy comma string migrate into the typed list, in their original order. Whitespace is trimmed, empty entries dropped, and case-insensitive duplicates collapsed to the first spelling. The migration runs once.
- **R3.** The legacy `customVocabulary` defaults key is left in place and never written again, so an older build still sees the words as they were at upgrade time.
- **R4.** Every reader and writer uses the typed list. Covered: the Words tab, Services › Add to Sotto Vocabulary, accepting a correction, import/export, both speech engines' vocabulary hints, and caret-casing. Recognition input stays a plain list of word strings.
- **R5.** A word still can't contain a comma. Typing or pasting "a, b" adds two words.
- **R6.** The export file format is unchanged (`words` is a list of strings, no ids). Old and new exports import the same way.
- **R7.** Words tab behavior is otherwise unchanged: add, duplicate notice, remove one, Clear All, word count, and live refresh when a word arrives via Services while the tab is open.

### Scope Boundaries

- Not included: visual redesign of the chips, in-place rename UI, and fuzzy vocabulary post-correction (a separate Todoist task: "Strengthen vocab post-correct beyond exact match").
- No change to `VocabularyInput`, `AppSettings.vocabularyEntries(from:)`, or the import parsers for superwhisper and Wispr Flow, beyond their call targets.

### Success Criteria

- Upgrading an install that has words shows the same words, in the same order, in the Words tab, and dictation still uses them.
- Chips are keyed by id. Removing one word leaves the other chips' identities untouched.

## Planning Contract

### Key Technical Decisions

- **KTD1 — `VocabWord` model.** Add `struct VocabWord: Codable, Identifiable, Hashable { var id = UUID(); var text: String }` to `Sotto/Models/VocabularyRules.swift`, with a doc comment matching the other two types. Choosing this over a bare `[String]`: R1 needs ids, and this mirrors the existing typed rules.
- **KTD2 — Storage.** Add `AppSettings.vocabularyWords: [VocabWord]`, stored as JSON under a new key `vocabularyWords` with the existing private `decoded`/`encode` helpers, exactly like `replacements`. Remove the public `customVocabulary` property so the compiler finds every caller. Keep `vocabularyList: [String]` as a read-only computed projection (`vocabularyWords.map(\.text)`), so engines, caret fitting, and export callers don't need to change.
- **KTD3 — Migration.** Add a one-time block in `AppSettings.init`, following the existing `did…` flag pattern: a key named `didMigrateVocabularyWords`. When the flag is absent and `vocabularyWords` has no data, read the legacy string with `defaults.string(forKey: "customVocabulary")`. Parse it through `VocabularyInput.additions(from:existing: [])`, which already does trimming, dropping empties, case-insensitive dedupe, and keeping order (R2). If any words result, write them, then set the flag. Do not remove the legacy key (R3). The flag stops a later downgrade-then-upgrade from re-importing the legacy string over newer edits. Words added in an old build after downgrading won't come forward, which is acceptable.
- **KTD4 — Mutation helpers on `AppSettings`.** `addToVocabulary(_:)` keeps its signature and return value (the added strings) and appends `VocabWord`s. Add `removeVocabularyWord(id:)`. Clear All sets `vocabularyWords = []`. This keeps the UI, the Services provider, and the import `apply` on one code path.

### Sequencing

Do U1 first (model, storage, migration, tests). U2 and U3 depend on U1 compiling and are independent of each other.

## Implementation Units

### U1. Typed storage and migration

- **Goal:** R1, R2, R3, plus the `AppSettings` side of R4.
- **Files:** `Sotto/Models/VocabularyRules.swift`, `Sotto/Models/AppSettings.swift` (vocabulary block at roughly lines 290–325, and `init`). New test file `SottoTests/VocabularyWordsTests.swift`.
- **Approach:** KTD1–KTD4. `vocabularyList` becomes `vocabularyWords.map(\.text)`. `addToVocabulary` dedupes case-insensitively against existing words and appends new `VocabWord`s. Logs, if any, contain counts only (AGENTS.md: never log vocabulary).
- **Test scenarios** (use isolated `UserDefaults(suiteName:)` as in `SottoTests/SpeechEngineTests.swift` `isolatedSettings()`; seed the legacy key *before* constructing `AppSettings`):
  - Legacy `" Sotto, Core ML,,core ml , Telugu "` migrates to `["Sotto", "Core ML", "Telugu"]` in order.
  - Ids are stable: two reads and a fresh `AppSettings` on the same defaults return the same ids.
  - The migration runs once: change `vocabularyWords` after the first init, construct again, and the edits survive with no re-import.
  - The legacy key is untouched after migration.
  - With no legacy key, you get an empty list, the flag is set, and no data is written.
  - `addToVocabulary(["sotto", "New"])` on an existing `Sotto` returns `["New"]` and appends one word.
  - `removeVocabularyWord(id:)` removes only that word, and the other ids are unchanged.
  - `vocabularyList` mirrors `vocabularyWords` texts.

### U2. Words tab on typed words

- **Goal:** R4, R5, R7, plus id-keyed chips.
- **Files:** `Sotto/Views/VocabularyView.swift`.
- **Approach:** Replace the `customVocabulary: String` state with `words: [VocabWord]`, loaded from `settings.vocabularyWords`. Use `ForEach(words)` (id identity). Remove by id through `settings.removeVocabularyWord(id:)`. Add through `VocabularyInput.additions(from: newWord, existing: words.map(\.text))` and `settings.addToVocabulary`. Clear All sets an empty list. The `UserDefaults.didChangeNotification` refresh compares `settings.vocabularyWords != words`. Call `onSave` as before.
- **Test scenarios:** Covered by U1 at the settings level. Check the UI manually (see Verification).

### U3. Remaining callers

- **Goal:** R4, R6.
- **Files:** `Sotto/Services/VocabularyImportService.swift` (`apply` keeps using `addToVocabulary`; `current` keeps `vocabularyList`, so there is likely no change), `Sotto/AppState.swift` (`acceptCorrection` and `fittedToCaret`, which already use the helpers, so there is likely no change). Also the test call sites `SottoTests/SpeechEngineTests.swift:66` and `SottoTests/RedesignVisualTests.swift:86`, which set `customVocabulary` and switch to `vocabularyWords = [VocabWord(text: …)]` or `addToVocabulary`.
- **Approach:** Let the compiler find the remaining `customVocabulary` uses after KTD2 removes the property. `TranscriptionEngine.swift:64`, `RemoteWhisperTranscriptionEngine.swift:24`, and `VocabularyServiceProvider` need no change.
- **Test scenarios:** The existing `testVocabularyRunsBeforeSingleReplacementPass` passes with the new setter. Add an export round-trip check in `VocabularyWordsTests`: export JSON still has `"words": [String]`, and importing it back adds no duplicates.

## Verification Contract

- Run `xcodegen generate` after adding `SottoTests/VocabularyWordsTests.swift`. `project.yml` sources the whole `SottoTests` folder, but the generated `.xcodeproj` lists files explicitly, so a new file needs a regenerate. `project.yml` itself doesn't change.
- Run the unit tests with the `Sotto` scheme (`xcodebuild … test`, per `SETUP.md`). Focus on `VocabularyWordsTests` and `SpeechEngineTests`, then the full suite.
- Run `./scripts/build.sh`, then `./scripts/build-and-install.sh`, and report whether the build passed.
- Manual check on the installed app, which already has CSV words: the Words tab shows the same words in order. Add, remove, and Clear All work. Services › Add to Sotto Vocabulary appears live in an open tab. A dictation still applies vocabulary spelling.

## Definition of Done

- Nothing in `Sotto/` or `SottoTests/` reads or writes `customVocabulary`, except the migration's read of the legacy string.
- U1 tests and the existing suite pass, and the build and install succeed.
- No dead code from abandoned approaches is left. No logging of word text.
- PR opened against `main` and linked in Conductor, with a Todoist comment linking the PR (per the backlog workflow).

## Review note

ce-plan's `ce-doc-review` pass and Phase 5.4 handoff menu were skipped because this session is in plan mode. Plan approval below stands in for the handoff. Doc review can run on the repo copy after approval if you want it.
