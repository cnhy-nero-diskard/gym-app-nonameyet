# Design

## Context

The universal APK uses the existing release key. Flutter currently gates the journal on Firebase and Android lacks the package install permission. Update checks must work even during setup.

## Goals / Non-Goals

Keep startup nonblocking and downloads deliberate. Exclude background downloads, mandatory upgrades, personal and debug builds, and preview channels.

## Decisions

1. Start a device-level coordinator outside the Firebase gate after first render. Keep Settings available through Firebase connection and auth waits. Store the last automatic attempt before networking, coalesce concurrent checks and handle clock rollback conservatively. Manual checks bypass the interval. Use the official pawisdom GitHub Releases API anonymously with timeouts. Filter drafts and prereleases, validate stable tag and paired public filenames and compare integer codes. Show plain text notes. Treat malformed metadata as unavailable.
2. Keep a skipped code locally. Later suppresses the current prompt until the next eligible launch. Serialize discovery presentation, transfer, verification and installation; invalidate queued offers when a new check starts, suppress conflicting actions while an operation is active, and apply file cleanup and verification only to the active transfer. Recheck foreground and workout state before prompting or installing. Defer while logging, including unsaved edits, and until the current session's rest timer is authoritatively idle. A failed or unresolved rest read stays unsafe and offers retry. Manual checks may reveal skipped builds. Never transmit journal or account data.
3. Stream only the selected release asset over HTTPS to private temporary storage with size limits and cancellation. Accept only expected GitHub asset delivery redirects. Parse exactly one checksum entry bound to the APK basename. The hash detects corruption. Use Android signature verification over the actual archive and compare its sole signer with the installed release signer to establish identity. Match package dev.diskard.pawisdom, tag version and advertised code, then require a strictly higher code.
4. Use an Android platform bridge with REQUEST_INSTALL_PACKAGES. Check source permission only after explicit intent, offer system settings if needed and revalidate on return. Hand a verified file to the system installer through a scoped read-only content URI. Never infer success from launching the installer. Confirm installed version on next start.
5. Keep an update result deferred while journal or rest state is unsafe. If the draft fails before its first snapshot, direct the user to sign out; Settings on the sign-in/setup surface can present the result without bypassing the journal guard. Record rest status immediately but defer update-notifier rebuilds until after an in-progress frame.

## Risks / Trade-offs

- Network failures and API limits must leave startup unaffected. Surface errors only for user actions.
- Android may terminate the process during installation. Keep workout state safe before handoff, remove abandoned files on restart and avoid deleting files while the installer reads them.

## Migration Plan

The first public build containing the updater needs direct installation. Use two sequential signed builds for the upgrade test. Retain direct installation as recovery and ship fixes with a higher code.
