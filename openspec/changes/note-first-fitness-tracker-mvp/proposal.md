# Proposal

## Why

Freeform workout notes are quick to write, but they make it tedious to find the last comparable set, remember how it felt, and decide what to do next in the gym. A note-first personal fitness tracker can help during training and give lifting, cardio, pickleball, body weight, and recovery a shared history.

## What Changes

- Start an Android workout from a freeform note or paste a routine and do its exercises in any order. Keep a configurable rest timer and the next target visible between sets, then enter the finished exercise as one line.
- Interpret the user's shorthand inline with editable rules. Preview and correct interpretations of past notes before importing them.
- Use comparable training history to offer optional weight and rep targets per set. Suggest an unfinished exercise or a substitute based on the user's gym equipment.
- Bring manually logged and imported activity, weigh-ins, effort, and recovery together in fitness history.
- Import Arboleaf weigh-ins from its XLSX or CSV export and read completed activities through Android Health Connect. Validate the Huawei Health to Health Sync route with real workout records.

## Capabilities

### New Capabilities

- `workout-notes` covers live note editing, session controls, rest timing, and training context.
- `workout-interpretation` covers shorthand rules, inline annotations, and reviewed historical note imports.
- `training-guidance` covers flexible routines, equipment-aware next exercises and swaps, and optional progression targets.
- `fitness-history` covers reviewing activity, comparable lifting results, body weight, and recovery.
- `fitness-data-import` covers Arboleaf export and Health Connect activity imports.

### Modified Capabilities

## Impact

The project starts with a Flutter Android app and Firestore-backed storage. The app uses a backend model for interpreting notes and the Android Health Connect API for reading activities when access is granted.
