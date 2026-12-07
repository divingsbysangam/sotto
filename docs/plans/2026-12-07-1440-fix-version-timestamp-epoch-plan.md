---
title: Version Timestamp Epoch Alignment - Plan
type: fix
date: 2026-12-07
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Version Timestamp Epoch Alignment - Plan

Source: [Todoist: Align transcript_versions.created_at epoch](https://app.todoist.com/app/task/align-transcript-versions-created-at-epoch-6hwM4J7HPg2wPgQ4). The task has no comments.

## Goal Capsule

- **Objective:** Every timestamp in `history.sqlite` means the same thing. Earlier Versions keep their date, time, and order through the upgrade, and any reader that compares a version's time with its transcript's time gets the right answer.
- **Means:** Store version times as seconds since 2001 and convert existing rows once, gated by the database's schema version (KTD1, KTD2).
- **Authority:** This plan's Product Contract, then KTDs, then repo conventions (`AGENTS.md`).
- **Stop conditions:** Stop and ask if `PRAGMA user_version` is already non-zero on a real install, or if another reader of `transcript_versions.created_at` turns up outside `HistoryStore`.
- **Execution profile:** One PR against `main`, then `./scripts/build-and-install.sh` so the user can test the installed app.

---

## Product Contract

### Summary

Move `transcript_versions.created_at` onto the 2001 reference epoch that `transcripts.timestamp` and `notes.created`/`updated` already use. Rewrite stored rows once in a transaction that is safe to retry. Nothing changes in the Earlier Versions list.

### Problem Frame

`HistoryStore` writes and reads version times with `timeIntervalSince1970` (`Sotto/Models/HistoryStore.swift`, `addVersion` and `versions(of:)`). Every other time column in the file uses `timeIntervalSinceReferenceDate`, and the schema comments say so. The Todoist task says versions sort and display wrongly. They don't: the column is internally consistent, so `HistoryView`'s Earlier Versions list is correct today.

The real defect is that one SQLite file holds two epochs 31 years apart, and nothing in the column records which one it uses. Any query that compares a version with its transcript, any raw-SQL reader such as `SottoCLI/HistoryReader.swift` (which already assumes 2001 for `transcripts`), or a future export of versions would get wrong results without any error. The longer the mismatch stays, the more stored rows need converting.

### Requirements

**Storage**

- R1. New version rows store `created_at` in seconds since 2001, the same as `transcripts.timestamp`.
- R2. The schema comment on `created_at` states its epoch, matching the comments on `transcripts.timestamp` and `notes.created`.

**Upgrade**

- R3. Existing version rows are converted to the 2001 epoch with their absolute date and time unchanged, so the Earlier Versions list shows the same dates in the same newest-first order.
- R4. Each row is converted exactly once, across relaunches, repeated opens of the store, and a failed earlier attempt.
- R5. If the conversion cannot complete, history still opens on that launch, versions still show correct dates, and the conversion is retried on the next launch.

### Scope Boundaries

- `transcripts` and `notes` columns are unchanged. They already use 2001.
- `SottoCLI` and `TranscriptExportService` don't read `transcript_versions`, so they don't change.
- Accepted: a build without this change, installed from an older workspace, shows converted versions with 1990-era dates while it runs. Only the display is wrong, and the next fixed build repairs anything that build wrote (KTD2).
- Not built: a general migration framework. `user_version = 1` is the only schema step this work needs. Revisit when a second schema change arrives.
- Not built: copying `history.sqlite` aside before the rewrite. The rewrite is one transactional, exactly reversible subtraction on a single column of a small table. Revisit if a later migration touches more data or isn't reversible.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Use the 2001 reference epoch for `created_at`.** Two of the three time-bearing tables and the CLI reader already use it, and `Date` stores its value against that reference, so round trips are exact. Moving `transcripts` and `notes` to 1970 instead would rewrite far more data for no gain.
- KTD2. **Convert with `UPDATE … SET created_at = created_at - 978307200 WHERE created_at > 1.5e9`, and set `PRAGMA user_version = 1` in the same `BEGIN IMMEDIATE` transaction, on every open.** The offset is `Date.timeIntervalBetween1970AndReferenceDate`.
  - The version is stored in the database header and commits or rolls back with the rewrite, so rows can never end up converted with the version unbumped, or the reverse.
  - The per-row threshold is what makes the rewrite exactly-once. Every 1970-epoch version row is above 1.5e9, because the versions feature dates from 2026. No 2001-epoch value reaches 1.5e9 until July 2048. So the `WHERE` clause converts each 1970 row once and never touches a converted one.
  - Running on every open is a no-op once nothing is above the threshold. It also repairs rows that a build without this change writes into an already-converted table. That case is real here: every Conductor workspace installs to `/Applications/Sotto.app` and shares `~/Library/Application Support/Sotto/history.sqlite`, and workspaces branched from an older `main` still write 1970 values. Gating on `user_version` alone would leave those rows dated around 2058 and pinned to the top of Earlier Versions for good.
  - Rejected: a separate metadata table. It adds schema to store one integer that SQLite already provides.
- KTD3. **Choose the epoch the store reads and writes from the schema version it opened with.** Until a rewrite has committed on this database (`user_version` at least 1), `addVersion` and `versions(of:)` keep using 1970. This prevents corruption after a failed rewrite: if new rows went in as 2001 next to unconverted 1970 rows, the retry would subtract the offset from the new rows too and move them about 31 years into the past. With this rule, rows written before a successful rewrite are converted with the rest. Rejected: returning `nil` from `init` when the rewrite fails. The manager would then fall back to `history.json`, which was moved aside after the SQLite migration, and the user would see an empty history for that launch.
- KTD4. **Run the conversion inside `HistoryStore.init`, right after schema creation.** Whether the versions API is correct depends on it, so every code path that opens the store, including tests and `TranscriptionHistoryManager`, gets a converted or knowingly unconverted store with no extra call. A failure is logged through `HistoryStore.logger` and the store is still returned (R5), the same retry-next-launch approach `removeLegacyMeetings` uses.

### High-Level Technical Design

```mermaid
flowchart TB
  A[Open history.sqlite, create schema] --> C[BEGIN IMMEDIATE: shift rows above 1.5e9 by -978307200, set user_version = 1, COMMIT]
  C -->|committed| E[Version epoch = 2001]
  C -->|failed: ROLLBACK, log| B{user_version already >= 1?}
  B -->|yes| E
  B -->|no| F[Version epoch = 1970 for this launch; retry next launch]
```

A new database takes the same path: its table is empty, so the `UPDATE` changes nothing and the version moves to 1. A failed repair on an already-converted database keeps the 2001 epoch, and any older-build rows left unconverted are fixed on the next successful open.

---

## Implementation Units

### U1. Store version timestamps in the 2001 epoch, converting existing rows once

**Goal:** Version timestamps share the store's epoch, existing rows are converted exactly once, and a failed conversion leaves history fully usable.

**Requirements:** R1, R2, R3, R4, R5

**Dependencies:** None

**Files:**
- Modify: `Sotto/Models/HistoryStore.swift`
- Create: `SottoTests/HistoryVersionEpochTests.swift`

**Approach:**
1. After the schema `exec` in `init`, run the KTD2 transaction. Roll back and log on any failure.
2. Keep the epoch to use for versions in one private stored property (KTD3). Set it to 2001 when step 1 committed or `user_version` was already 1 or more, and to 1970 otherwise.
3. Route the encode in `addVersion` and the decode in `versions(of:)` through that property, so no call site hard-codes either epoch.
4. Add the epoch comment to the `created_at` column (R2), and give `user_version` a one-line note near the schema as the store's schema version.

**Patterns to follow:**
- `removeLegacyMeetings()` in `Sotto/Models/HistoryStore.swift` for the `BEGIN IMMEDIATE`, `COMMIT`, and `ROLLBACK` shape and its Bool-returning `exec`.
- `SottoTests/LegacyMeetingCleanupTests.swift` for temp-directory fixtures and the raw `sqlite3` `sql`/`count` helpers, including the `RAISE(ABORT, …)` trigger used to force a failure.
- The schema comments on `transcripts.timestamp` and `notes.created`.

**Test scenarios:**
- New database: `addVersion` stores a raw `created_at` within a few seconds of `Date().timeIntervalSinceReferenceDate`, `user_version` reads 1, and `versions(of:)` returns a `createdAt` within a few seconds of now.
- Legacy row: open a store, then with raw SQL set `user_version = 0` and insert a version whose `created_at` is a fixed date in 1970 seconds. Reopening the store leaves raw `created_at` equal to that date's 2001-epoch value, `versions(of:)` returns the same `Date`, and `user_version` is 1.
- Idempotent: open the legacy fixture twice in a row. The raw value is shifted only once.
- Order is kept: two legacy rows an hour apart, then one new `addVersion` after conversion. `versions(of:)` returns all three newest first, each with its original date.
- Cross-table: save a transcript stamped now, add a version right away, and compare the raw columns in SQL. `created_at - transcripts.timestamp` is between 0 and 60 seconds. This fails on the unfixed code, where the gap is about 978,307,200 seconds.
- Older-build row: with `user_version` already 1, insert a raw 1970-epoch version as a pre-change build would, then reopen. The row reads back with its correct date and sorts by it. Rows already in 2001 seconds are unchanged.
- Failed conversion: legacy fixture plus a `BEFORE UPDATE ON transcript_versions` trigger that raises. Opening the store returns a non-nil store, `user_version` stays 0, the legacy row's raw value is unchanged, `versions(of:)` still shows the correct date, and a new `addVersion` stores a 1970-epoch value.
- Retry after failure: drop the trigger from the previous scenario and reopen. The legacy row and the version added during the failed launch both read back with correct dates in newest-first order, and `user_version` is 1.
- Existing coverage keeps passing unchanged: the versions cascade in `HistoryMigrationTests` and the versions assertions in `LegacyMeetingCleanupTests` and `RedesignLifecycleTests`.

These tests run against a real SQLite file, so they catch storage-format and transaction bugs. They don't cover how `HistoryView` renders dates. That code only formats a `Date` and doesn't change here.

**Verification:** The new tests and all existing `SottoTests` pass. On the installed app, the Earlier Versions list for an entry re-cleaned before the upgrade shows the same dates as before.

---

## Verification Contract

| Gate | Command or check | Proves |
|---|---|---|
| Unit tests | `./scripts/build.sh test` | R1–R5 through `HistoryVersionEpochTests`, with no regressions in existing history tests |
| Installed app | `./scripts/build-and-install.sh`, then open History on an entry with Earlier Versions | Dates and order match what was shown before the upgrade (R3) |

## Definition of Done

- U1 test scenarios are implemented and pass with `./scripts/build.sh test`.
- No code path outside `HistoryStore` hard-codes an epoch for `transcript_versions`.
- The app is rebuilt and installed with `./scripts/build-and-install.sh`.
- No leftover experimental code or abandoned approaches remain in the diff.
