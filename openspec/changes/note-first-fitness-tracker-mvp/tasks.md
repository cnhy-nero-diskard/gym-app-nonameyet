# Tasks

## 1. Android and Firebase foundation

- [x] 1.1 Scaffold the Flutter Android app with Today and History entry points. Verify that it launches on an Android emulator.
- [x] 1.2 Add Firebase Authentication, owner-scoped Firestore records, and access rules. Verify that two test accounts can each save and reopen their own records and that cross-account access is denied.

## 2. Live workout note

- [x] 2.1 Implement a freeform draft with resume and Finish controls and durable line edits. Verify that a signed-in user can write one line for a finished exercise, finish offline, reopen the app, and sync later.
- [x] 2.2 Implement the configurable rest countdown and local completion alert. Verify the deadline across lock and resume, including a device where alert access is unavailable.
- [x] 2.3 Add manual cardio and sport entries, optional effort and before/after heart rate, and workout and recovery notes. Verify an elliptical warm-up, standalone pickleball, and a next-day soreness entry linked to its session.

## 3. Interpretation and historical notes

- [x] 3.1 Implement the typed annotation and personal rules, including defaults, aliases, and session-scoped equipment. Verify per-set sequences, a single repeated value, switched token order, missing fields, and the first-session-only Tower A note against fixtures.
- [x] 3.2 Add the authenticated model endpoint and live preview with correction and retry. Check turnaround, review accuracy, and cost on representative notes, and verify that edits and corrections survive a late response.
- [x] 3.3 Implement historical paste, session and row review, and approval with source retention. Verify that an undated session remains usable and that retrying an approved batch saves each session once.

## 4. Exercise and set guidance

- [x] 4.1 Add an editable gym profile with stations, aliases, attachments, shared stations, and known load increments. Verify that cable tower and handle variants can be selected and recalled independently.
- [x] 4.2 Add paste, review, and reuse for routines and integrate Next into the note. Verify that exercises can be finished out of order and that same-station suggestions keep other unfinished exercises available.
- [x] 4.3 Add model-assisted substitutions constrained by the gym list and stations marked busy. Verify that choosing a substitute updates the routine item and that a completed log records the actual variant.
- [x] 4.4 Show comparable prior sets and explain optional progression targets. Verify same-setup matching, repeat and accept choices, known weight increments, and the fallback for missing or unconfirmed history.
- [x] 4.5 Connect the chosen plan to the rest display and optional Hard feedback. Verify that a revision applies only to remaining targets and that the finished note supplies the actual weight and reps.

## 5. Fitness history

- [x] 5.1 Add a chronological timeline and detail views with sources, original notes, linked recovery, and undated imports. Verify that each record opens from the correct account and the source remains visible.
- [x] 5.2 Add comparable lifting progress and the body-weight trend. Verify rep changes at equal load on the same setup and a consistent body-weight display with both kg and lb inputs.

## 6. External data imports

- [x] 6.1 Verify the Arboleaf column mapping using a real export sample and implement CSV preview and save. Verify that an overlapping export adds only new valid readings and shows rows that need review.
  - CSV selection, column mapping, preview and deduplicated save are implemented.
  - Verified on a real export from 2026-12-13: an XLSX workbook of 96 readings from 2026-10-11 to 2026-12-13 with `Measure Time` (`MM/DD/YYYY HH:MM:SS`) and `Weight(kg)`. Added XLSX reading, `Measure Time` mapping and month-first dates. All 96 rows parse with no problems, and a re-read with five readings unsaved offers those five as new and the other 91 as already included. Tests use a synthetic workbook with the same layout. Opening the workbook from the phone file picker and saving it to Firestore have not been run on a device.
- [x] 6.2 Implement Health Connect availability, opt-in, exercise reads, and separately permitted heart-rate reads. Verify completed workouts with activity-only permission and manual logging when the connection is unavailable.
- [x] 6.3 Add refresh, source identity, label corrections, and removal for connected workouts. Verify that repeated reads preserve one copy and respect edits, removal, and a disabled connection.

## 7. End-to-end verification

- [x] 7.1 Run `flutter analyze` and build the Android debug APK. On a device, import older sets, choose an available exercise from a pasted routine, glance at a target during rest, log the finished exercise, and confirm that its actual sets and later recovery appear in history.
  - Verified on an API 37 emulator with Firebase Auth, Firestore and a local model. Actual sets and linked recovery were checked through History.
- [x] 7.2 Verify the Huawei Health to Health Sync to Health Connect route on an Android phone with a real pickleball session and a cardio session. Record how time, duration, activity labels, and heart-rate details arrive, and verify the generic-label correction when applicable.
  - Health Connect integration was first tested separately on synthetic records.
  - Verified on 2026-12-13 on a physical phone (2406APNFAG) with the debug build against the local Firebase emulators. One refresh read 9 completed sessions from 2026-12-07 to 2026-12-11, all from `nl.appyhapps.healthsync` with no source title.
  - Time and duration: start and end times arrive per session. The user confirmed both pickleball sessions match Huawei Health (2026-12-10, 1 h 8 m; 2026-12-11, 3 h 46 m).
  - Labels: cardio and gym sessions arrive with specific types (Walking, Elliptical, Strength training). Pickleball arrives as the generic Workout type, because Health Connect has no pickleball type.
  - Heart rate: every session carried associated samples, from 16 to 1,495, shown as a BPM range.
  - Generic-label correction: both pickleball sessions were relabelled in History. A second refresh kept the edited labels and the original activity, and still held one copy of each of the 9 sessions.

## Addendum

- Follow-up idea from the 7.2 device check, outside this change: make labelling a connected workout quicker to reach than History, then the record, then Edit activity label. For example, prompt to label generic Workout imports right after a refresh.
