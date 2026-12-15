# Design

## Context

lib/main.dart waits for connectFirebase before rendering SignIn. lib/account.dart falls back to native configuration that public builds lack; personal builds compile the project into the APK. Firestore and AI settings use default instances, and the same UID can appear in different projects. Native rest timer and health import preferences are keyed by UID alone. lib/live_note.dart enqueues Firestore writes after awaited model calls and debounced previews.

## Goals / Non-Goals

Support one signed APK and one active project per installation. Leave provisioning, offline-only storage and changes to model selection outside this change.

## Decisions

1. Resolve emulator mode first. Otherwise load a validated, versioned record from private device storage excluded from backup. When the record is absent, render setup before touching Firebase singletons, or the migration gate when legacy state is present (see Migration Plan). This avoids a failed default initialization poisoning retry. Initialize the default app at most once per process and only from the record. Before journal access, check that the app's options match the record and bind Auth, Firestore, App Check and AI to that app.
2. Register one publisher Android OAuth client for the package and release SHA-1. Enable Firebase Management API, configure consent and check verification requirements before rollout. Explain that read access covers accessible projects. Request firebase.readonly only on tap, page through projects and Android apps, match the exact package and decode getConfig. Keep tokens in memory only, request no offline grant and clear references on success, failure and cancellation. Explain that Google may retain consent and how to revoke it.
3. Feed both sources into one parser. Select exactly one matching client, check project_info.project_id and project_number, an Android mobilesdk_app_id carrying that number and a usable current_key. Compare discovery results to the selected project and app. A file alone cannot establish live access. Show identity before committing the four fields atomically, then initialize FirebaseOptions, App Check and the existing email sign-in. Offer repair on service errors.
4. Quiesce before disconnect. Route every Firestore write through a writer bound to a connection generation. Disconnect first closes the generation: freeze edits, cancel debounce timers, listener subscriptions and in-flight model and preview work, and discard any result that resolves after its generation closed. Discarded model results leave the annotation pending for retry. Only then wait for pending writes with a bounded timeout. If the wait times out or writes remain, reopen the generation and keep the connection. Otherwise persist a disconnect marker, sign out, terminate Firestore, clear persistence and project-specific local state, then clear the record. Keep device-level update preferences.
5. Never reuse the native default app for another configuration. FlutterFire cannot reliably dispose it, and initialization can succeed before App Check or Auth fails. End every change of active configuration with a real process restart through a native helper. This covers completed disconnect, failed setup after initialization, and connecting another project after repair. Repair that keeps the same record may retry App Check and sign-in in process. On launch, a disconnect marker resumes cleanup before any journal renders. Initialize from the old record, clear persistence before other Firestore use, sign out, clear local state and the record, then restart again. Never initialize another record while a marker exists.
6. Key project-specific local state by project ID and UID, including native rest timer and health import preferences. Treat unkeyed state as legacy.

## Risks / Trade-offs

- OAuth consent may be unavailable. Keep local import independent and never send the file to a backend.
- Play Integrity on another project remains unverified. Test the same signed APK on an unrelated prepared project first. Record the outcome and escalate a failed attestation before rollout. Preserve existing AI fallback behavior and never ship debug tokens.
- Document SHA-256 registration, Auth, rules, AI Logic and App Check separately from publisher OAuth setup. Keep AI monitoring off.
- A process restart interrupts the user. Restart only on a confirmed project change or after cleanup, and say so before it happens.

## Migration Plan

The bridge is a prerequisite. Allocate its version code above every personal code ever installed (tool/build_release.sh accepts --build-number), and the first public code above the bridge. The bridge is a private, directly installed build with the same signer. Before the journal opens, it imports the compiled values once with confirmation and writes the record. It also tags legacy local state with the compiled project ID and marks migration so disconnect cannot silently reconnect. It then waits for pending writes to sync before telling the owner to upgrade.

The public APK never infers provenance. When it finds legacy state but no record or migration marker, it shows a migration gate before initializing Firebase. Legacy state means Firebase Auth or Firestore persistence or unkeyed native preferences. The gate offers no setup and never reads, purges or adopts the legacy state into another project. It explains how to install a repair bridge. The repair bridge is the private build with a code above the installed public APK, installed over it without uninstalling. It then runs the normal migration, pending writes included. Keep private builds available until every owner device has upgraded.
