# Design

## Context

This is a greenfield Flutter Android app with Firebase storage. The user writes the completed exercise once, after all sets, and looks at the phone briefly between sets. They pick an open station from a rough routine and consult their own lifting history for targets. See [the proposal](proposal.md) for scope.

## Goals / Non-Goals

**Goals**

- Keep typing, rest timing, and cached workout guidance responsive on a weak connection.
- Preserve enough source context to inspect an AI interpretation or reproduce a load comparison later.
- Make the first build usable for personal workouts and incremental imports.

**Non-Goals**

- Food tracking and live wearable streaming.

## Decisions

### Keep the active workout usable on the phone

Use Firebase Authentication for a stable owner ID and Cloud Firestore for the signed-in user's settings, routines, sessions, and history. The MVP assumes one active editor per workout. Give note lines stable IDs and save text and annotation revisions separately so a pending interpretation can update its own fields. Use the mobile Firestore client's persistence for cached reads and queued edits. Keep the active rest deadline and selected set on the phone so a restart can restore them. [Firestore offline data](https://firebase.google.com/docs/firestore/manage-data/enable-offline)

Today opens the note, with fitness history one action away. Selecting an exercise makes its history and proposed targets visible. Rest starts the local countdown and advances the visible plan cue. The completed line supplies the performed sets. Schedule a local alert when Android permits it and derive the visible countdown from the deadline on return. A timer adjustment applies to the same rest period. [Android alarm scheduling](https://developer.android.com/develop/background-work/services/alarms)

### Preserve the source and validate interpretations

Keep original text and a typed interpretation for each line. Store the per-field unit, setup, source of any default or inference, and the rule revision used. Parse the regular numeric forms on the phone, including attached units, `rps`, and per-set sequences. Resolve explicit row values first, then scoped session notes, then the user's saved rules. Leave any remaining guess labelled for review. A session header applies only to the matching exercises in its block.

Send settled lines and relevant rules and equipment context to an authenticated model endpoint for aliases, free-text context, and ambiguous fields. Use one provider initially and keep its credentials on the backend. Use the same annotation format for the model's historical import preview. Validate the response before use and match it to the input revision and review state so late results cannot displace a later edit or correction. Keep raw text available while the preview is pending. Historical imports stage the proposed sessions for review and use stable session IDs within each approved batch so the user can retry safely.

### Build targets from recorded sets and the chosen setup

Store an editable gym list with station identities, aliases, attachments, shared stations, and known load increments. Use the pasted routine's remaining moves for Next, favoring an unfinished move at the same station. Let the user pick any remaining exercise based on what they find open. For Swap, send the intended movement and available equipment to the model. Validate each candidate against the gym list and busy stations, then record the variant the user actually logs.

Pull the latest dated, resolved sets for the selected exercise and setup as the baseline. Keep units as reported and convert compatible values for display and comparison. Use the app's progression rule with context from the interpreted workout notes, reported effort, and linked recovery. When recent comparable sets were completed with room left, propose one change with its reason. Use one additional rep on a single set or a verified machine increment when the history supports a load increase. Use a repeat target when history or recovery gives weak support for an increase. During rest, a quick effort signal can prompt a revised target for a remaining set. The user must accept a proposed change to put it in the plan.

### Import activities and weigh-ins with source identity

Parse the Arboleaf export on the phone and preview timestamps, values, and units using headers verified against a real export. The real export is an XLSX workbook with one sheet of text cells: `Measure Time` as `MM/DD/YYYY HH:MM:SS` in local time, `Weight(kg)` with the unit in the header, and about 50 further body composition and device columns. The app reads the first sheet of the workbook with a built-in reader and still accepts CSV. Year-last dates are read month first unless a value shows a day-first order, and the user can change the order in the preview. Treat source rows with the same resolved timestamp, measurement, and unit as repeat readings. Keep the original values and show validation problems in the preview. [Arboleaf CSV export](https://www.arboleaf.com/apps/frequently-asked-questions)

Use Health Sync as the optional connection from Huawei Health to Android Health Connect. At enablement, explain that connected workouts will appear in the private Firebase-backed timeline. Read exercise sessions on demand and on returning to the timeline while enabled. Read heart-rate details with separate permission and attach them when they can be associated with the activity. Preserve time range, source title, and record ID, and allow a distinct user-facing label for generic activities. Upsert using the source record ID and its origin. Preserve edited labels across refreshes and retain the source identity of deliberately removed entries so repeated reads respect the removal. [Health Sync connections](https://healthsync.app/about/) · [Health Connect data types](https://developer.android.com/health-and-fitness/health-connect/data-types) · [Health Connect read access](https://developer.android.com/health-and-fitness/health-connect/read-data)

## Risks / Trade-offs

- **Ambiguous historical entries.** Keep unknown weights, units, reps, or stations visible to the user. Use only comparable resolved sets for numeric progression.
- **Model turnaround.** Measure preview time, correction rate, and cost on representative notes. Common numeric lines can render while contextual interpretation is pending.
- **Phone and watch behavior.** Check the rest alert with the screen locked. Test a pickleball session and a cardio session through Huawei Health, Health Sync, and Health Connect to see which titles, durations, and heart-rate details arrive. Manual activity logging remains available on devices with limited access. On the user's phone, Health Sync delivered specific types for cardio and gym sessions, the generic Workout type for pickleball, no source titles, and heart-rate samples for every session. [Health Connect availability](https://developer.android.com/health-and-fitness/health-connect/availability)

## Open Questions

- Which model meets the preview needs on representative notes at acceptable cost?
